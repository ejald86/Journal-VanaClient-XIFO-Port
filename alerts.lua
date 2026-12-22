-- Journal for vana-client (XIFO) -- the alerts.
--
-- Lines in the chat log, as the add-on's announce.lua and zonebanner
-- did, for the three moments a journal speaks:
--
--   * a zone entered with a quest under way there,
--   * a quest or mission completed,
--   * an item gathered that a quest under way wants.
--
-- The completions and the item alerts are remembered between sessions
-- (storage.character), so nothing is said twice.

local M = {}

local tracker = require('tracker')
local entries = require('entries')
local inventory = require('inventory')

local SEEN_MAX = 4000
local ITEM_ALERTS_MAX = 500

-- The completions already announced, this session and the sessions
-- before it.
local seen = nil
local first_poll = true

local function seen_key(kind, area, id, name)
    return tostring(kind) .. ':' .. tostring(area) .. ':'
        .. tostring(id) .. ':' .. tostring(name)
end

local function ensure_seen()
    if seen ~= nil then
        return
    end

    seen = {}
    local saved = storage.character.journal_seen

    if type(saved) == 'table' then
        for _, key in ipairs(saved) do
            seen[key] = true
        end
    end
end

local function remember_seen()
    local list = {}

    for key in pairs(seen) do
        list[#list + 1] = key
    end

    table.sort(list)

    -- Keep the newest when it grows past the cap.
    if #list > SEEN_MAX then
        local trimmed = {}

        for index = #list - SEEN_MAX + 1, #list do
            trimmed[#trimmed + 1] = list[index]
        end

        list = trimmed
    end

    storage.character.journal_seen = list
    storage.save()
end

-- Announce one completion, unless it was announced already. The first
-- poll of a fresh install says nothing: everything completed before the
-- Journal was ever run is not news.
local function note_completion(kind, area, id, name, what)
    local key = seen_key(kind, area, id, name)

    if seen[key] then
        return
    end

    seen[key] = true

    if not first_poll then
        chat.add(('Journal: %s complete: %s'):format(what, tostring(name)))
    end
end

-- The completions, polled once a second while the state is dirty.
function M.Poll()
    if settings.get('alerts') == false then
        return
    end

    ensure_seen()

    for _, category in ipairs(tracker.GetQuestCategories()) do
        for _, quest in ipairs(tracker.GetQuestArea(category)) do
            if quest.status == 'completed' then
                note_completion('quest', category, quest.id, quest.name, 'quest')
            end
        end
    end

    for _, line in ipairs(entries.MissionAreas()) do
        for _, mission in ipairs(tracker.GetMissionArea(line.area)) do
            if mission.status == 'completed' then
                note_completion('mission', line.area, mission.id, mission.name,
                    'mission (' .. line.name .. ')')
            end
        end
    end

    remember_seen()
    first_poll = false
end

-- The zone alert: the quests under way in the zone just entered.
function M.OnZone(zone)
    if settings.get('alerts') == false then
        return
    end

    local ok, zone_name = pcall(res.zone, zone)

    if not ok or type(zone_name) ~= 'string' then
        return
    end

    zone_name = zone_name:lower()
    local lines = {}

    for _, category in ipairs(tracker.GetQuestCategories()) do
        for _, quest in ipairs(tracker.GetQuestArea(category)) do
            if quest.status == 'active'
                and type(quest.zone) == 'string'
                and quest.zone:lower() == zone_name then

                lines[#lines + 1] = quest.name
            end
        end
    end

    if #lines > 0 then
        chat.add(('Journal: quests under way here: %s'):format(
            table.concat(lines, ', ')))
    end
end

-- The item alert: an item the player just gained, that a quest under way
-- wants and that is now complete.
--
-- The wants come from the quest's items field: "3x Sheepskin", "Gold
-- Thread" or a comma-separated list.
local function quest_wants(quest)
    local out = {}
    local field = quest.items

    if type(field) ~= 'string' or field == '' then
        return out
    end

    for raw in field:gmatch('[^,]+') do
        local part = raw:gsub('^%s*(.-)%s*$', '%1')
        local count, name = part:match('^(%d+)x%s+(.+)$')

        if count then
            out[#out + 1] = { count = tonumber(count), name = name }
        elseif part ~= '' and not part:lower():find('gil', 1, true) then
            out[#out + 1] = { count = 1, name = part }
        end
    end

    return out
end

local function item_alerts_table()
    local st = storage.character
    local done = st.journal_item_alerts

    if type(done) ~= 'table' then
        done = {}
        st.journal_item_alerts = done
    end

    return done
end

function M.OnItem(id)
    if settings.get('alerts') == false then
        return
    end

    local ok, record = pcall(res.item, id)

    if not ok or record == nil or record.name == nil then
        return
    end

    local name = record.name
    local lowered = inventory.Normalise(name)
    local have = inventory.Count(name)

    if have == 0 then
        return
    end

    local done = item_alerts_table()
    local say = {}

    for _, category in ipairs(tracker.GetQuestCategories()) do
        for _, quest in ipairs(tracker.GetQuestArea(category)) do
            if quest.status == 'active' then
                for _, want in ipairs(quest_wants(quest)) do
                    if inventory.Normalise(want.name) == lowered
                        and have >= want.count then

                        local key = tostring(quest.id) .. ':' .. lowered

                        if not done[key] then
                            done[key] = true
                            say[#say + 1] = ('%s (%d/%d)'):format(
                                tostring(quest.name), have, want.count)
                        end
                    end
                end
            end
        end
    end

    if #say > 0 then
        -- Keep the list small: start again when it grows too long.
        local count = 0

        for _ in pairs(done) do
            count = count + 1
        end

        if count > ITEM_ALERTS_MAX then
            storage.character.journal_item_alerts = {}
        end

        chat.add(('Journal: %s: %s'):format(name, table.concat(say, ', ')))
        storage.save()
    end
end

return M