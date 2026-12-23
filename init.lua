-- Journal for vana-client (XIFO).
--
-- The quest and mission journal of Vana'diel, ported from Kxteel's
-- Journal add-on (Journal.V0.4.7) as shipped with XI: Forever Offline:
-- every mission and every quest with its steps, the ones under way
-- marked, a checklist you tick off, the entries you pin kept in a
-- tracker window, and lines in the chat log when you enter a zone with a
-- quest under way, finish one, or gather what a quest wants.
--
--   https://github.com/Kxteel/ffxi-journal
--
-- The state comes from the server's quest and mission logs (packet
-- 0x056, see tracker.lua) and from what the client already holds
-- (game.quests). The browsing, the checklist and the tracker are this
-- mod's own, drawn with ui.window.
--
-- Phase 1 of the port: the core journal, with the compass — the distance
-- to the NPC a step waits for, and its mark over it in the world. The
-- routing, the Vana'diel catalogues and the chat room of the add-on come
-- in later phases.

local tracker = require('tracker')
local entries = require('entries')
local marks = require('marks')
local inventory = require('inventory')
local alerts = require('alerts')
local browse = require('browse')
local pinned = require('pinned')
local compass = require('compass')
local i18n = require('i18n')

-- The settings ----------------------------------------------------------------

local function apply_settings()
    local language = settings.get('language')
    i18n.set_language(language == 'Spanish' and 'es' or 'en')
    entries.show_not_started = settings.get('not_started') ~= false
end

-- The state, kept between sessions ------------------------------------------------

-- The add-on kept the last state the server sent in its settings, so a
-- reload did not start empty until the next zone; the same, in storage.
local function save_state()
    if tracker.IsLoaded() then
        storage.character.journal_state = tracker.Serialize()
        storage.save()
    end
end

local function restore_state()
    local saved = storage.character.journal_state

    if type(saved) == 'table' then
        tracker.Restore(saved)
    end
end

-- What the server has already sent this session, seeded by name.
local function seed_from_game()
    local ok, quests = pcall(game.quests)

    if ok and type(quests) == 'table' then
        tracker.SeedQuests(quests)
    end
end

-- The windows -------------------------------------------------------------------------

local function refresh()
    browse.Refresh()
    pinned.Refresh()
    compass.Refresh()
end

-- The login: register the packet hook, take back the last state, seed
-- what the client holds, and show the tracker.
local permission_warned = false

local function initialise()
    -- The packet hook is the state's source while it is allowed. Without
    -- packets.read it refuses to register; the Journal then runs on what
    -- the client's own journal holds (game.quests) and must not die here,
    -- so the seed below still runs.
    local ok = pcall(tracker.Initialize)

    if not ok and not permission_warned then
        permission_warned = true
        chat.add('Journal: the server\'s quest and mission logs need the '
            .. 'packets.read permission (/lua grant journal packets.read). '
            .. 'Until then the Journal follows the client\'s own journal.')
    end

    apply_settings()
    restore_state()
    seed_from_game()

    if settings.get('tracker') ~= false then
        pinned.Open()
    end

    local ok, zone = pcall(game.zone)

    if ok and zone ~= nil then
        alerts.OnZone(zone)
    end

    refresh()
end

events.on('load', function()
    initialise()
end)

events.on('login', function()
    -- The mods load at the login, so this usually repeats the load;
    -- every step is idempotent. A mod loaded with /lua load in the
    -- world gets the world state right away.
    initialise()
end)

events.on('logout', function()
    save_state()
end)

events.on('unload', function()
    save_state()
end)

events.on('zone_change', function(zone)
    alerts.OnZone(zone)
    refresh()
end)

events.on('item_add', function(bag, slot, id, count)
    inventory.Invalidate()
    alerts.OnItem(id)
end)

events.on('item_change', function(bag, slot, id, count, previous)
    inventory.Invalidate()

    if count > (previous or 0) then
        alerts.OnItem(id)
    end
end)

events.on('item_remove', function()
    inventory.Invalidate()
end)

events.on('settings_changed', function()
    apply_settings()
    refresh()
end)

-- The poll: once a second, keep the state in step with the client's own
-- journal while no server record has arrived (no packets.read, or the
-- mod loaded after the logs were sent), and while the state moved,
-- announce, keep it and refresh the windows.
timer.every(1.0, function()
    if not tracker.IsLoaded() then
        -- The seed is idempotent, and game.quests() follows the server's
        -- updates through the client's own parsing, so this keeps the
        -- Journal honest even without the packet hook.
        seed_from_game()
    end

    if tracker.IsMissionDirty() or tracker.IsQuestDirty() then
        tracker.ClearMissionDirty()
        tracker.ClearQuestDirty()
        alerts.Poll()
        save_state()
        refresh()
    end
end)

-- The commands ----------------------------------------------------------------------------

local function status_lines()
    local lines = {}

    if tracker.IsLoaded() then
        lines[#lines + 1] = 'Journal: state loaded from the server.'
    else
        lines[#lines + 1] = 'Journal: no server records yet. The Journal '
            .. 'follows the client\'s own journal; grant packets.read '
            .. '(/lua grant journal packets.read) for the server\'s logs.'
    end

    local quest_active, quest_done, quest_total = 0, 0, 0

    for _, quest in ipairs(tracker.GetQuestList()) do
        quest_total = quest_total + 1

        if quest.status == 'active' then
            quest_active = quest_active + 1
        elseif quest.status == 'completed' then
            quest_done = quest_done + 1
        end
    end

    lines[#lines + 1] = ('Journal: quests: %d under way, %d of %d completed.')
        :format(quest_active, quest_done, quest_total)

    local mission_active, mission_done, mission_total = 0, 0, 0

    for _, line in ipairs(entries.MissionAreas()) do
        for _, mission in ipairs(tracker.GetMissionArea(line.area)) do
            mission_total = mission_total + 1

            if mission.status == 'active' then
                mission_active = mission_active + 1
            elseif mission.status == 'completed' then
                mission_done = mission_done + 1
            end
        end
    end

    lines[#lines + 1] = ('Journal: missions: %d under way, %d of %d completed.')
        :format(mission_active, mission_done, mission_total)

    lines[#lines + 1] = ('Journal: %d of %d entries pinned.')
        :format(#marks.Pins(), marks.MAX_PINS)

    return lines
end

commands.register('journal', function(...)
    local words = { ... }
    local arg = tostring(words[1] or ''):lower()

    if arg == '' or arg == 'missions' or arg == 'quests' then
        browse.Open(arg == 'quests' and 2 or 1)
    elseif arg == 'tracker' then
        pinned.Toggle()
    elseif arg == 'compass' then
        compass.Toggle()
    elseif arg == 'done' then
        -- The compass window's Done button, as a word: the step the
        -- target waits for, ticked off.
        local ok, info = compass.MarkStepDone()

        if ok then
            chat.add(('Journal: ticked off step %d of "%s": %s')
                :format(info.index, tostring(info.name), tostring(info.text)))
        else
            chat.add('Journal: ' .. tostring(info))
        end
    elseif arg == 'questmarks' then
        compass.ToggleQuestMarks()
        chat.add('Journal: quest marks ' .. (compass.QuestMarksEnabled() and 'on' or 'off'))
    elseif arg == 'status' then
        for _, line in ipairs(status_lines()) do
            chat.add(line)
        end
    elseif arg == 'help' then
        chat.add("Journal: //journal [missions|quests|tracker|compass|done|questmarks|status]")
    else
        chat.add('Journal: unknown order "' .. arg
            .. '". //journal [missions|quests|tracker|compass|done|questmarks|status]')
    end
end)

-- For the offline test (xifo-mods/tests/test_journal.lua).
JOURNAL = {
    tracker = tracker,
    entries = entries,
    marks = marks,
    inventory = inventory,
    alerts = alerts,
    browse = browse,
    pinned = pinned,
    compass = compass,
    i18n = i18n,
    status_lines = status_lines,
}

return JOURNAL