-- Journal for vana-client (XIFO) -- the player's own marks.
--
--   * the steps of a quest or mission ticked off (the checklist),
--   * the pinned entries of the tracker window,
--   * a short note for each entry.
--
-- The add-on kept these in its settings file (personal.lua); here they
-- live in storage.character, one set per character, saved as JSON. All
-- keys are strings, as storage asks for id-indexed keys.

local M = {}

local MAX_PINS = 8
local NOTE_MAX = 240

M.MAX_PINS = MAX_PINS
M.NOTE_MAX = NOTE_MAX

-- The key of one entry: kind, area, id and name (missions of different
-- lines can share an id, so the area is part of the key too).
local function key(kind, area, id, name)
    return tostring(kind or ''):lower()
        .. ':' .. tostring(area or '')
        .. ':' .. tostring(id or '')
        .. ':' .. tostring(name or '')
end

M.Key = key

-- storage.character is replaced at login and logout; read it afresh.
local function store()
    return storage.character
end

-- The checklist ----------------------------------------------------------------

local function marks_table(k)
    local all = store().journal_marks

    if type(all) ~= 'table' then
        return nil
    end

    return all[k]
end

-- Whether step `index` of the entry is ticked off.
function M.IsMarked(kind, area, id, name, index)
    local marks = marks_table(key(kind, area, id, name))

    if type(marks) ~= 'table' then
        return false
    end

    -- storage turns number keys into text; accept both.
    return marks[tostring(index)] == true or marks[index] == true
end

-- Ticks step `index` on or off. Returns true when it is now ticked.
function M.ToggleMark(kind, area, id, name, index)
    local st = store()
    local all = st.journal_marks

    if type(all) ~= 'table' then
        all = {}
        st.journal_marks = all
    end

    local k = key(kind, area, id, name)
    local marks = all[k]

    if type(marks) ~= 'table' then
        marks = {}
        all[k] = marks
    end

    local sk = tostring(index)
    local now = not (marks[sk] == true or marks[index] == true)

    if now then
        marks[sk] = true
    else
        marks[sk] = nil
        marks[index] = nil
    end

    -- Drop the entry when no step is ticked any more.
    local empty = true

    for _ in pairs(marks) do
        empty = false
        break
    end

    if empty then
        all[k] = nil
    end

    storage.save()

    return now
end

-- Clears every ticked step of the entry.
function M.ClearMarks(kind, area, id, name)
    local st = store()

    if type(st.journal_marks) == 'table' then
        st.journal_marks[key(kind, area, id, name)] = nil
    end

    storage.save()
end

-- How many of the entry's steps are ticked.
function M.MarkedCount(kind, area, id, name, steps)
    local count = 0

    for index = 1, #(steps or {}) do
        if M.IsMarked(kind, area, id, name, index) then
            count = count + 1
        end
    end

    return count
end

-- The first step that is not ticked yet, or nil when all are.
function M.NextStepIndex(kind, area, id, name, steps)
    for index = 1, #(steps or {}) do
        if not M.IsMarked(kind, area, id, name, index) then
            return index
        end
    end

    return nil
end

-- The pinned entries --------------------------------------------------------------

-- The pinned entries, in the order they were pinned.
function M.Pins()
    local pins = store().journal_pins

    if type(pins) ~= 'table' then
        return {}
    end

    return pins
end

-- The place of an entry among the pins, or nil.
function M.FindPin(kind, area, id, name)
    local k = key(kind, area, id, name)

    for index, pin in ipairs(M.Pins()) do
        if key(pin.kind, pin.area, pin.id, pin.name) == k then
            return index
        end
    end

    return nil
end

-- Pins the entry. Returns false and a reason when it is pinned already
-- or the tracker is full.
function M.AddPin(kind, area, id, name)
    if M.FindPin(kind, area, id, name) then
        return false, 'already pinned'
    end

    local st = store()
    local pins = st.journal_pins

    if type(pins) ~= 'table' then
        pins = {}
        st.journal_pins = pins
    end

    if #pins >= MAX_PINS then
        return false, ('the tracker is full (%d)'):format(MAX_PINS)
    end

    pins[#pins + 1] = {
        kind = tostring(kind or ''):lower(),
        area = tostring(area or ''),
        id = id,
        name = tostring(name or ''),
    }

    storage.save()

    return true
end

-- Unpins the pin at `index`.
function M.RemovePin(index)
    local st = store()

    if type(st.journal_pins) == 'table' then
        table.remove(st.journal_pins, index)
    end

    storage.save()
end

-- The notes -------------------------------------------------------------------------

-- The note of an entry, or ''.
function M.GetNote(kind, area, id, name)
    local notes = store().journal_notes

    if type(notes) ~= 'table' then
        return ''
    end

    return notes[key(kind, area, id, name)] or ''
end

function M.HasNote(kind, area, id, name)
    return M.GetNote(kind, area, id, name) ~= ''
end

-- Sets the note of an entry ('' removes it). One line, at most NOTE_MAX.
function M.SetNote(kind, area, id, name, text)
    text = tostring(text or '')
    text = text:gsub('%c', ' ')
    text = text:gsub('^%s*(.-)%s*$', '%1')

    if #text > NOTE_MAX then
        text = text:sub(1, NOTE_MAX)
    end

    local st = store()
    local notes = st.journal_notes

    if type(notes) ~= 'table' then
        notes = {}
        st.journal_notes = notes
    end

    local k = key(kind, area, id, name)

    if text == '' then
        notes[k] = nil
    else
        notes[k] = text
    end

    storage.save()

    return true
end

return M