-- Journal for vana-client (XIFO) -- the browsing layer over tracker.lua
-- and the data files: the mission lines and quest areas in the order the
-- Journal lists them, the entries of one area with their status, the step
-- texts, the requirements and the search.
--
-- The add-on drew all this with ImGui in its ui.lua and logic.lua; the
-- numbers and the wording come from the add-on, the shape is the mod's
-- own.

local M = {}

local tracker = require('tracker')
local i18n = require('i18n')
local clean = require('data.clean')
local era = require('data.era')

-- The mission lines, in the order the add-on's Journal lists them. The
-- names of the newer lines are the add-on's own data file headers.
local all_mission_lines = {
    { area = 'sandoria', name = "San d'Oria" },
    { area = 'bastok', name = 'Bastok' },
    { area = 'windurst', name = 'Windurst' },
    { area = 'zilart', name = 'Rise of the Zilart' },
    { area = 'cop', name = 'Chains of Promathia' },
    { area = 'toau', name = 'Treasures of Aht Urhgan' },
    { area = 'wotg', name = 'Wings of the Goddess' },
    { area = 'acp', name = 'A Crystalline Prophecy' },
    { area = 'mkd', name = "A Moogle Kupo d'Etat" },
    { area = 'asa', name = 'A Shantotto Ascension' },
    { area = 'abyssea', name = 'Abyssea' },
    { area = 'adoulin', name = 'Seekers of Adoulin' },
    { area = 'rov', name = "Rhapsodies of Vana'diel" },
    { area = 'tvr', name = 'The Voracious Resurgence' },
    { area = 'assault', name = 'Assault' },
    { area = 'campaign', name = 'Campaign Operations' },
}

-- The era this server lives in: the lines after ToAU stay hidden (the
-- same filter the launcher applies to the add-on; see data/era.lua).
local line_areas = {}

for _, line in ipairs(all_mission_lines) do
    line_areas[#line_areas + 1] = line.area
end

local in_era = {}

for _, area in ipairs(era.FilterMissionAreas(line_areas)) do
    in_era[area] = true
end

local mission_areas = {}

for _, line in ipairs(all_mission_lines) do
    if in_era[line.area] then
        mission_areas[#mission_areas + 1] = line
    end
end

local mission_area_names = {}

for _, line in ipairs(mission_areas) do
    mission_area_names[line.area] = line.name
end

-- The quest areas, in the order the tracker lists them (Crystal War is
-- not in this era; see data/era.lua).
local quest_areas = {
    { area = 'sandoria', name = "San d'Oria" },
    { area = 'bastok', name = 'Bastok' },
    { area = 'windurst', name = 'Windurst' },
    { area = 'jeuno', name = 'Jeuno' },
    { area = 'outlands', name = 'Outlands' },
    { area = 'other', name = 'Other' },
    { area = 'whitegate', name = 'Whitegate' },
}

local quest_area_names = {}

for _, area in ipairs(quest_areas) do
    quest_area_names[area.area] = area.name
end

-- Set from the mod's settings by init.lua: whether the lists show the
-- entries that are not under way.
M.show_not_started = true

-- The lines and areas ----------------------------------------------------------------

function M.MissionAreas()
    return mission_areas
end

function M.MissionAreaName(area)
    return mission_area_names[area] or area
end

function M.QuestAreas()
    return quest_areas
end

function M.QuestAreaName(area)
    return quest_area_names[area] or area
end

-- The entries of one area --------------------------------------------------------------

-- The tracker's entries carry no kind; the windows and the gate need to
-- know which is which. The cached entries take the mark once and keep it.
function M.Missions(area)
    local list = tracker.GetMissionArea(area) or {}

    for _, entry in ipairs(list) do
        entry.kind = 'mission'
    end

    return list
end

function M.Quests(category)
    local list = tracker.GetQuestArea(category) or {}

    for _, entry in ipairs(list) do
        entry.kind = 'quest'
    end

    return list
end

-- The step texts of an entry, cleaned and in the current language.
function M.Steps(entry)
    local out = {}
    local steps = entry and entry.steps

    if type(steps) ~= 'table' then
        return out
    end

    for index = 1, #steps do
        local step = steps[index]

        if type(step) == 'string' then
            out[#out + 1] = i18n.step(clean.step(step))
        end
    end

    return out
end

-- The status, for the lists and the sheet.
local status_info = {
    completed = { text = 'Completed', colour = { 120, 200, 120 } },
    active = { text = 'In progress', colour = { 230, 200, 90 } },
    not_started = { text = 'Not started', colour = { 150, 150, 150 } },
    hidden = { text = 'Hidden', colour = { 150, 150, 150 } },
}

function M.StatusInfo(status)
    return status_info[status] or status_info.not_started
end

function M.StatusText(status)
    return M.StatusInfo(status).text
end

-- Word-wrap on boundaries, hard-cutting a word longer than the width:
-- the windows are as wide as their content, so long text wraps here
-- rather than stretching the frame (the sheet at 60, the tracker's step
-- at 40, the compass at 52).
function M.Wrap(text, width)
    if type(text) ~= 'string' then
        text = tostring(text or '')
    end

    local lines = {}

    if #text <= width then
        return { text }
    end

    local current = ''

    for word in (text .. ' '):gmatch('(%S+)%s*') do
        if current == '' then
            current = word
        elseif #current + 1 + #word <= width then
            current = current .. ' ' .. word
        else
            lines[#lines + 1] = current
            current = word
        end

        while #current > width do
            lines[#lines + 1] = current:sub(1, width)
            current = current:sub(width + 1)
        end
    end

    if current ~= '' then
        lines[#lines + 1] = current
    end

    return lines
end

-- The search and the filters --------------------------------------------------------------

-- The entries to show: the search (name or step text) and the
-- not-started filter, both applied.
function M.Filter(list, search)
    local text = tostring(search or ''):lower()
    text = text:gsub('^%s*(.-)%s*$', '%1')

    local out = {}

    for _, entry in ipairs(list or {}) do
        local show = true

        if not M.show_not_started and entry.status == 'not_started' then
            show = false
        end

        if show and text ~= '' then
            show = false
            local name = tostring(entry.name or ''):lower()

            if name:find(text, 1, true) then
                show = true
            else
                local steps = entry.steps

                if type(steps) == 'table' then
                    for _, step in ipairs(steps) do
                        if type(step) == 'string'
                            and step:lower():find(text, 1, true) then

                            show = true
                            break
                        end
                    end
                end
            end
        end

        if show then
            out[#out + 1] = entry
        end
    end

    return out
end

-- The requirements ------------------------------------------------------------------------

-- The requirement line of an entry, from the data's own fields.
function M.RequirementText(entry)
    local parts = {}

    if entry.kind == 'mission' then
        if entry.rank and entry.rank ~= '' then
            parts[#parts + 1] = 'Rank: ' .. tostring(entry.rank)
        end
    else
        if entry.req and entry.req ~= '' then
            parts[#parts + 1] = tostring(entry.req)
        end

        if entry.prereq and entry.prereq ~= '' then
            parts[#parts + 1] = 'Requires: ' .. tostring(entry.prereq)
        end
    end

    return table.concat(parts, '  |  ')
end

-- The data quests by name, for the prerequisite check. Built once.
local quest_names = nil

local function find_quest(name)
    if quest_names == nil then
        quest_names = {}

        for _, quest in ipairs(tracker.GetQuestList()) do
            if type(quest.name) == 'string' then
                quest_names[quest.name:lower()] = quest
            end
        end
    end

    return quest_names[tostring(name):lower()]
end

local function player_level()
    local ok, player = pcall(game.player)

    if ok and player then
        return tonumber(player.main_level)
    end

    return nil
end

-- Whether the entry is available, and why not. Fame and job requirements
-- are shown but not gated: the client has no fame API, and a job gate
-- would need the job's abbreviation table. Level and prerequisite quests
-- are checked.
function M.Available(entry)
    -- Missions have no level or prerequisite gate; the data carries no
    -- kind field, so a non-quest gate would need one: gate on missions.
    if entry.kind == 'mission' then
        return true, ''
    end

    local reasons = {}

    local req = tostring(entry.req or '')
    local level = req:match('Lv%.?%s*(%d+)')

    if level then
        local have = player_level()

        if have and have < tonumber(level) then
            reasons[#reasons + 1] =
                ('Level %d required (you are %d)'):format(tonumber(level), have)
        end
    end

    local prereq = tostring(entry.prereq or '')

    if prereq ~= '' then
        local done, known = false, false

        -- Names separated by '/' are alternatives: any one completes it.
        for raw in prereq:gmatch('[^/]+') do
            local name = raw:gsub('^%s*(.-)%s*$', '%1')
            local quest = find_quest(name)

            if quest and quest.tracker_area and quest.tracker_id then
                known = true

                if tracker.GetQuestStatus(quest.tracker_area, quest.tracker_id)
                    == 'completed' then

                    done = true
                    break
                end
            end
        end

        if known and not done then
            reasons[#reasons + 1] = 'Requires: ' .. prereq
        end
    end

    return #reasons == 0, table.concat(reasons, '; ')
end

return M