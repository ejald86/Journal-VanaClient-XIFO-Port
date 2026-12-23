-- Journal for vana-client (XIFO) -- the Journal windows.
--
--   * "journal": the browsing window. Missions and quests on their pages,
--     one area at a time, a search line, and the Open / Pin / Unpin
--     buttons for the chosen entry.
--   * "journal_sheet": the sheet of one entry. Its steps as a checklist
--     (a click ticks a step off), its note, and the same buttons.
--
-- The add-on drew these with ImGui in its ui.lua; here they are
-- ui.window descriptions, as the vana-client mods do. The wording follows
-- the add-on.

local M = {}

local tracker = require('tracker')
local entries = require('entries')
local marks = require('marks')

-- The tracker window module requires this one, so it is loaded on first
-- use rather than at load time; by then both are complete.
local tracker_window

local function pinned_mod()
    if tracker_window == nil then
        tracker_window = require('pinned')
    end

    return tracker_window
end

local function refresh_tracker_window()
    pinned_mod().Refresh()
end

-- The compass opens this one's sheets, so it too is loaded on first use.
local compass_mod

local function compass_mod_get()
    if compass_mod == nil then
        compass_mod = require('compass')
    end

    return compass_mod
end

local function refresh_compass()
    compass_mod_get().Refresh()
end

-- The client's text element draws one line: a long line runs out of the
-- window's frame (the modern UI draws it unclipped; the classic one cuts
-- it with "..."). So long lines are wrapped here, on words, at a width
-- that fits the windows in both UIs: 60 characters of the game's font
-- stay inside the 620-wide sheet's frame whatever the font path.
local WRAP_WIDTH = 60

local function wrap_text(text)
    return entries.Wrap(text, WRAP_WIDTH)
end

-- A passage goes in as a lines element: one entry per wrapped line, drawn
-- as lines of one block in either UI (the text element is a single line:
-- the classic page cuts it, the modern one stretches to it).
local function lines_element(prefix, text, dim)
    local lines = {}

    for _, line in ipairs(wrap_text(text)) do
        local entry = { text = line }

        if dim then
            entry.tone = 'muted'
        end

        lines[#lines + 1] = entry
    end

    return { type = 'lines', id = prefix, lines = lines }
end

-- What the player is looking at. Kept here so a rebuild shows the same
-- place.
local view = {
    page = 1,           -- 1 the missions, 2 the quests
    mission_area = 1,   -- the index into entries.MissionAreas()
    quest_area = 1,     -- the index into entries.QuestAreas()
    search = '',
    mission_selected = 0,
    quest_selected = 0,
    sheet = nil,        -- { kind, area, id, name } of the open sheet
}

local open = { journal = false, journal_sheet = false }

-- Which step each step-list row belongs to: a long step wraps over several
-- rows (the window is as wide as its widest cell, so wrapping keeps it at
-- its spec width), and a click on any of its rows ticks that step.
local sheet_steps = {}

-- The rows --------------------------------------------------------------------------------

local function marker(status)
    if status == 'completed' then
        return 'x'
    elseif status == 'active' then
        return '>'
    end

    return '-'
end

-- The hover line of an entry: where it is and what it pays.
local function hover_text(entry)
    local parts = {}

    if entry.kind == 'quest' then
        if entry.loc and entry.loc ~= '' then
            parts[#parts + 1] = tostring(entry.loc)
        end

        if entry.npc and entry.npc ~= '' then
            parts[#parts + 1] = 'From: ' .. tostring(entry.npc)
        end

        if entry.reward and entry.reward ~= '' then
            parts[#parts + 1] = 'Reward: ' .. tostring(entry.reward)
        end

        if entry.repeatable then
            parts[#parts + 1] = 'Repeatable'
        end
    else
        if entry.rank and entry.rank ~= '' then
            parts[#parts + 1] = 'Rank: ' .. tostring(entry.rank)
        end

        if entry.mission_type and entry.mission_type ~= '' then
            parts[#parts + 1] = tostring(entry.mission_type)
        end

        if entry.reward and entry.reward ~= '' then
            parts[#parts + 1] = 'Reward: ' .. tostring(entry.reward)
        end
    end

    return table.concat(parts, '\n')
end

local function entry_rows(list)
    local rows = {}

    for _, entry in ipairs(list) do
        local info = entries.StatusInfo(entry.status)
        local text = hover_text(entry)

        rows[#rows + 1] = {
            cells = { marker(entry.status), entry.name },
            colour = info.colour,
            hover = text ~= '' and { text = text } or nil,
        }
    end

    return rows
end

-- The lists of the moment -------------------------------------------------------------------

local function mission_area_list()
    return entries.MissionAreas()
end

local function quest_area_list()
    return entries.QuestAreas()
end

local function current_mission_area()
    return mission_area_list()[view.mission_area]
end

local function current_quest_area()
    return quest_area_list()[view.quest_area]
end

local function mission_entries()
    local line = current_mission_area()

    if line == nil then
        return {}
    end

    return entries.Filter(entries.Missions(line.area), view.search)
end

local function quest_entries()
    local area = current_quest_area()

    if area == nil then
        return {}
    end

    return entries.Filter(entries.Quests(area.area), view.search)
end

local function area_rows(list, current, kind)
    local rows = {}

    for index, area in ipairs(list) do
        local under = 0
        local shown = entries.Filter(
            kind == 'mission' and entries.Missions(area.area)
                or entries.Quests(area.area),
            ''
        )

        for _, entry in ipairs(shown) do
            if entry.status == 'active' then
                under = under + 1
            end
        end

        local text = under > 0
            and ('%s (%d under way)'):format(area.name, under)
            or area.name

        rows[#rows + 1] = {
            cells = { text },
            colour = index == current and { 230, 200, 90 } or nil,
        }
    end

    return rows
end

local function foot_text(list)
    local under = 0

    for _, entry in ipairs(list) do
        if entry.status == 'active' then
            under = under + 1
        end
    end

    return ('%d shown, %d under way'):format(#list, under)
end

-- The browsing window ----------------------------------------------------------------------------

local function build_journal()
    local missions = mission_entries()
    local quests = quest_entries()

    local page = view.page

    -- The toggle row's labels, as the sheet's Pin and Unpin: the word
    -- says what the click does now.
    local toggles = {
        pinned_mod().IsOpen() and 'Tracker: hide' or 'Tracker: show',
        compass_mod_get().IsOpen() and 'Compass: hide' or 'Compass: show',
        compass_mod_get().QuestMarksEnabled() and 'Quest marks: hide' or 'Quest marks: show',
    }

    ui.window('journal', {
        title = 'Journal',
        width = 560,
        help = 'The quests and missions of Vana\'diel. Choose an area, then an entry. '
            .. 'A tick marks the steps you have done; the tracker window keeps the ones you pin.',
        elements = {
            { type = 'input', id = 'search', filter = true, max = 64,
              text = view.search, label = 'Search' },
            { type = 'tabs', id = 'pages', items = { 'Missions', 'Quests' }, at = page },
            { type = 'buttons', id = 'toggles', items = toggles },

            { type = 'list', id = 'areas', page = 1, height = 5,
              rows = area_rows(mission_area_list(), view.mission_area, 'mission'),
              columns = { { width = 0 } },
              tip = 'The mission lines.' },
            { type = 'list', id = 'entries', page = 1, height = 12,
              rows = entry_rows(missions),
              columns = { { width = 20 }, { width = 0 } } },
            { type = 'buttons', id = 'actions', page = 1,
              items = { 'Open', 'Pin', 'Unpin' } },
            { type = 'text', id = 'foot', page = 1, dim = true,
              text = foot_text(missions) },

            { type = 'list', id = 'qareas', page = 2, height = 5,
              rows = area_rows(quest_area_list(), view.quest_area, 'quest'),
              columns = { { width = 0 } },
              tip = 'The quest areas.' },
            { type = 'list', id = 'qentries', page = 2, height = 12,
              rows = entry_rows(quests),
              columns = { { width = 20 }, { width = 0 } } },
            { type = 'buttons', id = 'qactions', page = 2,
              items = { 'Open', 'Pin', 'Unpin' } },
            { type = 'text', id = 'qfoot', page = 2, dim = true,
              text = foot_text(quests) },
        },
    })
end

-- The sheet window ---------------------------------------------------------------------------------

-- The entry the sheet shows, looked up fresh (its status may have moved).
local function sheet_entry()
    local sheet = view.sheet

    if sheet == nil then
        return nil
    end

    -- The area's cache holds the whole entry (a mission's rank, number,
    -- reward and type); GetMission alone returns a stripped one.
    if sheet.kind == 'mission' then
        for _, mission in ipairs(tracker.GetMissionArea(sheet.area)) do
            if tostring(mission.id) == tostring(sheet.id) then
                return mission
            end
        end

        return tracker.GetMission(sheet.area, sheet.id)
    end

    for _, quest in ipairs(tracker.GetQuestArea(sheet.area)) do
        if tostring(quest.id) == tostring(sheet.id) then
            return quest
        end
    end

    return nil
end

local function build_sheet()
    local entry = sheet_entry()

    if entry == nil then
        M.CloseSheet()
        return
    end

    local sheet = view.sheet
    local steps = entries.Steps(entry)
    local done = marks.MarkedCount(sheet.kind, sheet.area, sheet.id, sheet.name, steps)

    local rows = {}
    local step_of_row = {}

    for index, text in ipairs(steps) do
        local ticked = marks.IsMarked(sheet.kind, sheet.area, sheet.id, sheet.name, index)

        -- A long step wraps over several rows: the window is as wide as its
        -- widest list cell, so one long line would stretch the whole sheet.
        for part_index, part in ipairs(wrap_text(text)) do
            rows[#rows + 1] = {
                cells = { part_index == 1 and (ticked and 'x' or '-') or '', part },
                colour = ticked and { 120, 200, 120 } or nil,
                -- The tip keeps the whole step readable on the pointer.
                tip = text,
            }

            step_of_row[#step_of_row + 1] = index
        end
    end

    sheet_steps = step_of_row

    local status_line = entries.StatusText(entry.status)

    -- The sheet knows what it opened: the entries themselves carry no kind.
    if sheet.kind == 'mission' then
        if entry.rank and entry.rank ~= '' then
            status_line = status_line .. '  |  Rank: ' .. tostring(entry.rank)
        end
    elseif entry.repeatable then
        status_line = status_line .. '  |  Repeatable'
    end

    local info_parts = {}

    if sheet.kind == 'quest' then
        if entry.loc and entry.loc ~= '' then
            info_parts[#info_parts + 1] = tostring(entry.loc)
        end

        if entry.npc and entry.npc ~= '' then
            info_parts[#info_parts + 1] = 'From: ' .. tostring(entry.npc)
        end

        if entry.reward and entry.reward ~= '' then
            info_parts[#info_parts + 1] = 'Reward: ' .. tostring(entry.reward)
        end
    else
        if entry.number then
            info_parts[#info_parts + 1] = 'Mission ' .. tostring(entry.number)
        end

        if entry.mission_type and entry.mission_type ~= '' then
            info_parts[#info_parts + 1] = tostring(entry.mission_type)
        end

        if entry.reward and entry.reward ~= '' then
            info_parts[#info_parts + 1] = 'Reward: ' .. tostring(entry.reward)
        end
    end

    local req_line = entries.RequirementText(entry)
    local available, why = entries.Available(entry)

    if not available and why ~= '' then
        req_line = (req_line ~= '' and req_line .. '  |  ' or '') .. why
    end

    local pinned = marks.FindPin(sheet.kind, sheet.area, sheet.id, sheet.name) ~= nil

    -- The long lines (a reward, a requirement with its reason) are wrapped
    -- so they stay inside the frame.
    local elements = {}

    -- An empty section takes no room at all.
    local function add(prefix, text, dim)
        if text == nil or text == '' then
            return
        end

        elements[#elements + 1] = lines_element(prefix, text, dim)
    end

    add('s_status', status_line)
    add('s_info', table.concat(info_parts, '  |  '), true)
    add('s_req', req_line, true)
    add('s_progress', #steps > 0
        and ('Steps: %d of %d done'):format(done, #steps)
        or 'No steps recorded.')

    -- The columns keep a long step inside the frame (the modern UI draws
    -- a column-less cell unclipped). The height follows the rows: a list
    -- that reserves rows it has not got is a big empty box.
    elements[#elements + 1] = { type = 'list', id = 's_list',
        height = math.min(12, math.max(3, #rows)),
        rows = rows, columns = { { width = 20 }, { width = 0 } } }
    elements[#elements + 1] = { type = 'input', id = 's_note', label = 'Note',
        max = marks.NOTE_MAX,
        text = marks.GetNote(sheet.kind, sheet.area, sheet.id, sheet.name) }
    elements[#elements + 1] = { type = 'buttons', id = 's_actions',
        items = pinned and { 'Unpin', 'Compass', 'Clear marks', 'Close' }
            or { 'Pin', 'Compass', 'Clear marks', 'Close' } }

    ui.window('journal_sheet', {
        title = tostring(entry.name or sheet.name),
        width = 620,
        help = 'Click a step to tick it off. The note is yours: what is missing, who to ask.',
        elements = elements,
    })
end

-- The sheet API ------------------------------------------------------------------------------------

-- Opens the sheet of one entry. kind is 'mission' or 'quest'; for quests
-- area is the browsing category (the key of the quest data), as the
-- tracker's quest areas are keyed.
function M.OpenSheet(kind, area, id, name)
    view.sheet = {
        kind = kind,
        area = area,
        id = id,
        name = name,
    }

    build_sheet()
    open.journal_sheet = true
    ui.open('journal_sheet')
end

function M.CloseSheet()
    view.sheet = nil
    open.journal_sheet = false
    ui.close('journal_sheet')
end

-- The browsing API -----------------------------------------------------------------------------------

function M.Open(page)
    if page == 1 or page == 2 then
        view.page = page
    end

    build_journal()
    open.journal = true
    ui.open('journal')
end

-- Rebuilds whatever is open, after the state moved.
function M.Refresh()
    if open.journal then
        build_journal()
    end

    if open.journal_sheet then
        build_sheet()
    end
end

-- The chosen entry of the browsing window, or nil. Returns the entry,
-- its kind and the area the sheet should use (the quest's category).
local function chosen_entry()
    if view.page == 1 then
        local line = current_mission_area()
        local entry = mission_entries()[view.mission_selected]

        if entry and line then
            return entry, 'mission', line.area
        end

        return nil
    end

    local area = current_quest_area()
    local entry = quest_entries()[view.quest_selected]

    if entry and area then
        return entry, 'quest', area.area
    end

    return nil
end

-- The events -----------------------------------------------------------------------------------------

ui.on('journal', function(_, e)
    if e.kind == 'close' then
        open.journal = false
        return
    end

    if e.kind == 'set' and e.id == 'pages' then
        view.page = e.index
        view.mission_selected = 0
        view.quest_selected = 0
        build_journal()
        return
    end

    if e.kind == 'press' and e.id == 'toggles' then
        if e.index == 1 then
            pinned_mod().Toggle()
        elseif e.index == 2 then
            -- With no target set the compass says so in the chat, as the
            -- //journal compass command does.
            compass_mod_get().Toggle()
        elseif e.index == 3 then
            -- The quest-NPC overlay of the zone: the givers of the
            -- quests still to come, marked in the world in yellow.
            compass_mod_get().ToggleQuestMarks()
        end

        -- The labels follow the windows' state.
        build_journal()
        return
    end

    if e.kind == 'select' and e.id == 'areas' then
        view.mission_area = e.index
        view.mission_selected = 0
        build_journal()
        return
    end

    if e.kind == 'select' and e.id == 'qareas' then
        view.quest_area = e.index
        view.quest_selected = 0
        build_journal()
        return
    end

    if e.kind == 'select' and e.id == 'entries' then
        view.mission_selected = e.index
        local line = current_mission_area()
        local entry = mission_entries()[e.index]

        if entry and line then
            M.OpenSheet('mission', line.area, entry.id, entry.name)
        end

        return
    end

    if e.kind == 'select' and e.id == 'qentries' then
        view.quest_selected = e.index
        local area = current_quest_area()
        local entry = quest_entries()[e.index]

        if entry and area then
            M.OpenSheet('quest', area.area, entry.id, entry.name)
        end

        return
    end

    if e.kind == 'edit' and e.id == 'search' then
        view.search = e.text
        -- Only the rows change: no rebuild, the typing stays.
        if view.page == 1 then
            local list = mission_entries()
            ui.update('journal', 'entries', { rows = entry_rows(list) })
            ui.update('journal', 'foot', { text = foot_text(list) })
        else
            local list = quest_entries()
            ui.update('journal', 'qentries', { rows = entry_rows(list) })
            ui.update('journal', 'qfoot', { text = foot_text(list) })
        end

        return
    end

    if e.kind == 'press' and (e.id == 'actions' or e.id == 'qactions') then
        local entry, kind, area = chosen_entry()

        if entry == nil then
            return
        end

        if e.index == 1 then
            M.OpenSheet(kind, area, entry.id, entry.name)
        elseif e.index == 2 then
            local ok, why = marks.AddPin(kind, area, entry.id, entry.name)

            if ok then
                -- The tracker window follows the pin set live, as the
                -- sheet's own Pin button does.
                refresh_tracker_window()
            else
                chat.add('Journal: ' .. tostring(why))
            end
        elseif e.index == 3 then
            local index = marks.FindPin(kind, area, entry.id, entry.name)

            if index then
                marks.RemovePin(index)
                refresh_tracker_window()
            end
        end
    end
end)

ui.on('journal_sheet', function(_, e)
    if e.kind == 'close' then
        open.journal_sheet = false
        view.sheet = nil
        return
    end

    local sheet = view.sheet

    if sheet == nil then
        return
    end

    if e.kind == 'select' and e.id == 's_list' then
        -- A row belongs to a step; a step that wrapped took several rows.
        marks.ToggleMark(sheet.kind, sheet.area, sheet.id, sheet.name,
            sheet_steps[e.index] or e.index)
        build_sheet()
        refresh_compass()
        refresh_tracker_window()
        return
    end

    if e.kind == 'change' and e.id == 's_note' and e.text then
        marks.SetNote(sheet.kind, sheet.area, sheet.id, sheet.name, e.text)
        return
    end

    if e.kind == 'press' and e.id == 's_actions' then
        if e.index == 1 then
            -- The first button is Pin or Unpin, depending on the state.
            local pinned = marks.FindPin(sheet.kind, sheet.area, sheet.id, sheet.name)

            if pinned then
                marks.RemovePin(pinned)
            else
                marks.AddPin(sheet.kind, sheet.area, sheet.id, sheet.name)
            end

            build_sheet()
            refresh_tracker_window()
        elseif e.index == 2 then
            -- Point the compass at this entry: its window stands with the
            -- HUD, the NPC's mark over it in the world. The compass module
            -- is loaded on first use; by then both are complete.
            local compass = require('compass')

            compass.SetTarget(sheet.kind, sheet.area, sheet.id, sheet.name)
            compass.Open()
        elseif e.index == 3 then
            marks.ClearMarks(sheet.kind, sheet.area, sheet.id, sheet.name)
            build_sheet()
            refresh_compass()
            refresh_tracker_window()
        elseif e.index == 4 then
            -- Keep a note typed but not confirmed.
            local note = ui.get('journal_sheet', 's_note')

            if note and note.text then
                marks.SetNote(sheet.kind, sheet.area, sheet.id, sheet.name, note.text)
            end

            M.CloseSheet()
        end
    end
end)

return M