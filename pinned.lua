-- Journal for vana-client (XIFO) -- the tracker window.
--
-- The pinned entries and the step each one is waiting for, in a window
-- of its own that stands with the HUD. "Done" ticks the step off and
-- moves on; the sheet opens with "Open". The add-on's pinned.lua drew
-- the same window with ImGui.

local M = {}

local tracker = require('tracker')
local entries = require('entries')
local marks = require('marks')
local browse = require('browse')

local open = false
local selected = 0

-- The window is as wide as its widest list cell: the name is cut short
-- (the tip carries the whole of it on the pointer), while the step — the
-- part worth reading — wraps over rows instead of being cut.
local function cut(text, n)
    if #text > n then
        return text:sub(1, math.max(1, n - 3)) .. '...'
    end

    return text
end

-- The step's wrap width: 40 characters keep the wrapped step inside the
-- window's width in both UIs.
local STEP_WIDTH = 40

local function wrap(text, width)
    return entries.Wrap(text, width)
end

-- Which pin each row belongs to: a step that wrapped took several rows,
-- and a click on any of them chooses that pin.
local row_pins = {}

-- The rows: one per pin and per step line it waits for.
local function rows()
    local out = {}
    row_pins = {}

    for index, pin in ipairs(marks.Pins()) do
        local entry
        local fragments
        local step_tip

        if pin.kind == 'mission' then
            entry = tracker.GetMission(pin.area, pin.id)
        else
            for _, quest in ipairs(tracker.GetQuestArea(pin.area)) do
                if tostring(quest.id) == tostring(pin.id) then
                    entry = quest
                    break
                end
            end
        end

        if entry == nil then
            fragments = { '(not in the database)' }
        elseif entry.status == 'completed' then
            fragments = { 'Completed' }
        else
            local steps = entries.Steps(entry)
            local next_index = marks.NextStepIndex(
                pin.kind, pin.area, pin.id, pin.name, steps)

            if next_index == nil then
                fragments = { #steps > 0 and 'All steps ticked' or 'No steps recorded' }
            else
                local text = steps[next_index]

                -- The tip keeps the whole of it: the name, the step and
                -- its number.
                step_tip = ('%s — %d. %s'):format(tostring(pin.name), next_index, text)

                fragments = wrap(('%d. %s'):format(next_index, text), STEP_WIDTH)
            end
        end

        local status_cell = entry ~= nil and entries.StatusInfo(entry.status).text or '?'
        local name_cell = cut(tostring(pin.name), 26)

        for part_index, fragment in ipairs(fragments) do
            out[#out + 1] = {
                cells = {
                    part_index == 1 and status_cell or '',
                    part_index == 1 and name_cell or '',
                    fragment,
                },
                colour = index == selected and { 230, 200, 90 } or nil,
                tip = step_tip,
            }

            row_pins[#row_pins + 1] = index
        end
    end

    return out
end

local function foot()
    local pins = marks.Pins()

    if #pins == 0 then
        return 'Nothing pinned. Pin an entry from the Journal.'
    end

    return ('%d of %d pinned'):format(#pins, marks.MAX_PINS)
end

local function build()
    ui.window('journal_tracker', {
        title = 'Journal tracker',
        width = 560,
        hud = true,
        help = 'The pinned quests and missions. Click a row to choose it, '
            .. 'then "Done" ticks its step off.',
        elements = {
            -- The columns keep a long step inside the frame (the modern
            -- UI draws a column-less cell unclipped).
            { type = 'list', id = 'pins', height = 6, rows = rows(),
              columns = { { width = 70 }, { width = 110 }, { width = 0 } } },
            { type = 'buttons', id = 'pins_actions',
              items = { 'Done', 'Open', 'Remove' } },
            { type = 'text', id = 'pfoot', dim = true, text = foot() },
        },
    })
end

function M.Open()
    build()
    open = true
    ui.show('journal_tracker')
end

function M.Close()
    open = false
    ui.close('journal_tracker')
end

function M.Toggle()
    if open then
        M.Close()
    else
        M.Open()
    end
end

-- Whether the window stands: the journal's toggle row reads it.
function M.IsOpen()
    return open
end

-- Rebuilds when open, after the state or the pins moved.
function M.Refresh()
    if open then
        build()
    end
end

ui.on('journal_tracker', function(_, e)
    if e.kind == 'close' then
        open = false
        return
    end

    if e.kind == 'select' and e.id == 'pins' then
        -- A row belongs to a pin; a step that wrapped took several rows.
        selected = row_pins[e.index] or e.index

        if selected > #marks.Pins() then
            selected = 0
        end

        build()
        return
    end

    if e.kind == 'press' and e.id == 'pins_actions' then
        local pin = marks.Pins()[selected]

        if pin == nil then
            return
        end

        if e.index == 1 then
            -- Done: tick the step the entry waits for.
            local entry

            if pin.kind == 'mission' then
                entry = tracker.GetMission(pin.area, pin.id)
            else
                for _, quest in ipairs(tracker.GetQuestArea(pin.area)) do
                    if tostring(quest.id) == tostring(pin.id) then
                        entry = quest
                        break
                    end
                end
            end

            if entry ~= nil then
                local steps = entries.Steps(entry)
                local next_index = marks.NextStepIndex(
                    pin.kind, pin.area, pin.id, pin.name, steps)

                if next_index ~= nil then
                    marks.ToggleMark(pin.kind, pin.area, pin.id, pin.name, next_index)

                    -- The compass and the sheet read the same
                    -- checklist; they follow the tick.
                    require('compass').Refresh()
                    browse.Refresh()
                end
            end

            build()
        elseif e.index == 2 then
            browse.OpenSheet(pin.kind, pin.area, pin.id, pin.name)
        elseif e.index == 3 then
            marks.RemovePin(selected)

            if selected > #marks.Pins() then
                selected = 0
            end

            build()
        end
    end
end)

return M