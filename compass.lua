-- Journal for vana-client (XIFO) -- the compass.
--
-- Points at the NPC the current step of a chosen quest or mission waits
-- for: the window gives the distance and a word on how near it is, a
-- ring with the NPC's name over it marks the world, and when the NPC is
-- not loaded the spot the game data keeps it at stands marked the same
-- way -- ring and name over it, an arrow on the ground ahead of the
-- player pointing at it, and the distance to it in the window.
--
-- The add-on's compass.lua did this over Ashita's entities, its own
-- fixed positions and an ImGui window (journal/compass.lua, XI: Forever
-- Offline's Journal 0.4.7). The fixed positions carry over as they are
-- (data/npc_positions.lua, built from LandSandBoat's npcs.yaml, and
-- data/npcs.lua, the names the steps are matched against); the zone
-- routes stay for a later pass. The add-on's arrow stayed off there
-- while Ashita's heading was unconfirmed; the client's headings are
-- documented (0 east, pi/2 south), so the window gives the compass
-- point of the spot instead -- the arrow needs no heading at all.

local M = {}

local tracker = require('tracker')
local entries = require('entries')
local marks = require('marks')

-- The window's width, and the step's wrap width inside it.
local WIDTH = 440
local WRAP_WIDTH = 52

-- How often the window's lines and the world marks refresh (seconds).
local TICK = 0.5

-- The add-on's bands: the rounded distance, the colour, the word.
local PROXIMITY = {
    { 5, { 102, 230, 102, 255 }, "It's right here!" },
    { 20, { 255, 230, 77, 255 }, "You're very close.." },
    { 35, { 255, 153, 51, 255 }, "You're getting closer.." },
}

-- The marks' ids: one per kind, redrawn as the NPC moves.
local RING_ID = 'journal_compass_ring'
local LABEL_ID = 'journal_compass_label'
-- The arrow towards a fixed spot: the shaft and the two head strokes.
local ARROW_ID = 'journal_compass_arrow'
local ARROW_HEAD_IDS = { 'journal_compass_arrow_head1', 'journal_compass_arrow_head2' }

-- The arrow stands on the ground ahead of the player: the shaft runs
-- from here, the head's strokes come back from the tip.
local ARROW_START = 1.2
local ARROW_TIP = 2.8
local ARROW_HEAD = 0.9
local ARROW_HEAD_WIDTH = 0.55
local ARROW_HEIGHT = 0.4

local open = false

-- The state the marks stand for, refreshed with every tick: the frame
-- handler moves the arrow with the player and the rings with the NPCs
-- between ticks.
local marked = nil

-- The target as storage keeps it: { kind, area, id, name } or nil.
function M.GetTarget()
    local target = storage.character.journal_compass

    if type(target) ~= 'table' or target.kind == nil then
        return nil
    end

    return target
end

function M.SetTarget(kind, area, id, name)
    storage.character.journal_compass = {
        kind = tostring(kind),
        area = tostring(area),
        id = tostring(id),
        name = tostring(name),
    }

    storage.save()
end

function M.ClearTarget()
    storage.character.journal_compass = nil
    storage.save()
    M.DrawMark(nil)

    if open then
        ui.close('journal_compass')
        open = false
    end
end

-- The entry a target points at, or nil when the data has moved on.
local function entry_of(target)
    if target.kind == 'mission' then
        return tracker.GetMission(target.area, target.id)
    end

    for _, quest in ipairs(tracker.GetQuestArea(target.area)) do
        if tostring(quest.id) == tostring(target.id) then
            return quest
        end
    end

    return nil
end

-- Text -------------------------------------------------------------------------------
--
-- The matching is the add-on's (zonematch.normalize): lower case, no
-- apostrophes, square brackets turned round. A name only counts when it
-- starts with a capital in the step text, so ordinary words never match.

local function normalize(text)
    local s = tostring(text or ''):lower()

    s = s:gsub('%[', '('):gsub('%]', ')')
    s = s:gsub("'", ''):gsub('\226\128\153', ''):gsub('`', '')
    s = s:gsub('%s+', ' ')

    return s
end

-- The step text normalised, and where each of its characters came from
-- in the text as written (so a match can be checked against the caps).
local function normalize_map(text)
    local out, map = {}, {}
    local i, n = 1, #text

    while i <= n do
        local ch = text:sub(i, i)

        if ch == '\226' and text:sub(i + 1, i + 2) == '\128\153' then
            i = i + 3  -- the right single quote, as the data writes it
        elseif ch ~= "'" and ch ~= '`' then
            out[#out + 1] = (ch == '[' or ch == ']') and '(' or ch:lower()
            map[#map + 1] = i
            i = i + 1
        else
            i = i + 1
        end
    end

    return table.concat(out), map
end

-- The NPC names of the data (data/npcs.lua), longest first: the names
-- the step text is scanned for. Built once, as the add-on's list was.
local name_index = nil

local function load_names()
    if name_index ~= nil then
        return name_index
    end

    name_index = {}

    local ok, list = pcall(require, 'data.npcs')

    if ok and type(list) == 'table' then
        for _, name in ipairs(list) do
            local key = normalize(name)

            if #key >= 2 then
                name_index[#name_index + 1] = { key = key, name = name, length = #key }
            end
        end
    end

    table.sort(name_index, function(a, b)
        if a.length ~= b.length then
            return a.length > b.length
        end

        return a.name < b.name
    end)

    return name_index
end

-- The first NPC named in a step text: FindAllNames' first, the earliest
-- match, the longer name winning a tie, its capital and its word edges
-- checked against the text as written. nil when the step names none we
-- know.
function M.FindName(text)
    return M.FindAllNames(text)[1]
end

-- Every NPC the step text names, in the order they appear: a step like
-- "any Gate Guard: Argus (Port Bastok L-7), Cleades (Bastok Markets
-- D-11), Malduc (Metalworks J-8) or Rashid (Bastok Mines H-10)" names
-- the role first and the four guards after, and the one the data keeps
-- a spot for is not always the first named. FindName reads the first
-- of these; an overlapping match keeps the longer name.
function M.FindAllNames(text)
    if type(text) ~= 'string' or text == '' then
        return {}
    end

    local hay, map = normalize_map(text)
    local found = {}

    for _, entry in ipairs(load_names()) do
        local from = hay:find(entry.key, 1, true)

        while from ~= nil do
            local raw = map[from]
            local ch = raw ~= nil and text:sub(raw, raw) or ''
            local before = raw ~= nil and raw > 1 and text:sub(raw - 1, raw - 1) or ' '
            local to = map[from + entry.length - 1]
            local after = to ~= nil and to < #text and text:sub(to + 1, to + 1) or ' '

            -- A capital starts the name, and no word carries into it.
            if ch:match('%u') and not before:match('%w') and not after:match('%w') then
                found[#found + 1] = {
                    name = entry.name,
                    from = from,
                    to = from + entry.length - 1,
                }

                break
            end

            from = hay:find(entry.key, from + 1, true)
        end
    end

    -- Text order; at the same start, the longer name first.
    table.sort(found, function(a, b)
        if a.from ~= b.from then
            return a.from < b.from
        end

        return (b.to - b.from) > (a.to - a.from)
    end)

    -- Greedy: a name starting inside an earlier one is dropped.
    local out = {}
    local taken_to = 0

    for _, hit in ipairs(found) do
        if hit.from > taken_to then
            out[#out + 1] = hit.name
            taken_to = hit.to
        end
    end

    return out
end

-- The NPCs --------------------------------------------------------------------------------

-- The nearest loaded NPC whose name the current step (or the quest's own
-- NPC field) names. Only what the game has loaded can be found here; the
-- fixed positions below cover the rest.
local function find_loaded_npc(entry, step_text)
    local texts = {}

    if type(step_text) == 'string' and step_text ~= '' then
        texts[#texts + 1] = step_text:lower()
    end

    if entry ~= nil and type(entry.npc) == 'string' and entry.npc ~= '' then
        texts[#texts + 1] = entry.npc:lower()
    end

    if #texts == 0 then
        return nil
    end

    local ok, entities = pcall(game.entities, { kinds = { 'npc' } })

    if not ok or type(entities) ~= 'table' then
        return nil
    end

    local best

    for _, e in ipairs(entities) do
        local name = tostring(e.name or ''):lower()

        if #name >= 3 then
            for _, text in ipairs(texts) do
                if text:find(name, 1, true) then
                    if best == nil
                        or (e.distance or math.huge) < (best.distance or math.huge) then
                        best = e
                    end

                    break
                end
            end
        end
    end

    return best
end

-- The player as the client keeps it: the ground spot, the height and
-- the heading (0 east, pi/2 south, as the client's headings are).
-- game.player reads our own spot directly -- no entity scan, as the
-- frame handler's is -- and errors off-world, so it is called under
-- pcall.
local function player_state()
    local ok, player = pcall(game.player)

    if not ok or type(player) ~= 'table' or type(player.pos) ~= 'table' then
        return nil
    end

    return {
        x = player.pos.x or 0,
        y = player.pos.y or 0,
        z = player.pos.z or 0,
        heading = player.heading or 0,
    }
end

local function current_zone()
    local ok, zone = pcall(game.zone)

    if ok and type(zone) == 'number' then
        return zone
    end

    return nil
end

-- The fixed positions (data/npc_positions.lua): name -> { { zone, x, y,
-- height }, ... }, indexed by the normalised name. Built once, as the
-- add-on's were; the height is not used for the distance.
local positions = nil

local function load_positions()
    if positions ~= nil then
        return positions
    end

    positions = {}

    local ok, list = pcall(require, 'data.npc_positions')

    if ok and type(list) == 'table' then
        for name, spots in pairs(list) do
            positions[normalize(name)] = spots
        end
    end

    return positions
end

-- The fixed position of an NPC in the zone the player is in, or -- when
-- it is not in this zone -- the zones where it is. As the add-on's
-- compass: the distance from the player to the spot the game data keeps
-- the NPC at. nil when the data knows no such NPC.
function M.Lookup(name, zone, me)
    local spots = load_positions()[normalize(name)]

    if spots == nil or #spots == 0 or me == nil then
        return nil
    end

    local best

    for _, spot in ipairs(spots) do
        if spot[1] == zone then
            local dx = spot[2] - me.x
            local dz = spot[3] - me.z
            local distance = math.sqrt(dx * dx + dz * dz)

            if best == nil or distance < best.distance then
                best = {
                    zone = zone,
                    x = spot[2],
                    z = spot[3],
                    dx = dx,
                    dz = dz,
                    distance = distance,
                }
            end
        end
    end

    if best ~= nil then
        return best
    end

    -- Not in this zone: the zones where it is, in order, once each.
    local zones = {}

    for _, spot in ipairs(spots) do
        local seen = false

        for _, id in ipairs(zones) do
            if id == spot[1] then
                seen = true
                break
            end
        end

        if not seen then
            zones[#zones + 1] = spot[1]
        end
    end

    return { zones = zones }
end

-- The compass point of a direction: 0 east and pi/2 south, as the
-- client's headings are, so a direction's point needs no heading of the
-- player's at all. atan2 or atan, as the Lua under us keeps it (5.4 has
-- atan2, 5.5 folded it into atan with two arguments).
local atan2 = math.atan2 or math.atan

function M.PointOf(dx, dz)
    local a = atan2(dz, dx)
    local step = math.pi / 8

    if a >= 0 then
        if a < step then return 'east' end
        if a < 3 * step then return 'southeast' end
        if a < 5 * step then return 'south' end
        if a < 7 * step then return 'southwest' end

        return 'west'
    end

    if a > -step then return 'east' end
    if a > -3 * step then return 'northeast' end
    if a > -5 * step then return 'north' end
    if a > -7 * step then return 'northwest' end

    return 'west'
end

-- The arrow towards the spot: three short lines on the ground ahead of
-- the player -- the shaft, and the head's two strokes coming back from
-- the tip -- all in the direction of the spot. Where a bare line only
-- showed a direction, this reads as one at a glance.
local function arrow_of(me, known)
    local distance = known.distance

    if distance < 0.01 then
        return nil
    end

    local ux = known.dx / distance
    local uz = known.dz / distance
    local px, pz = -uz, ux  -- across the arrow, for the head's strokes

    -- y points down in the client's world (the target marker's ring is
    -- lifted off the floor the same way): up is a smaller y.
    local y = me.y - ARROW_HEIGHT
    local sx = me.x + ux * ARROW_START
    local sz = me.z + uz * ARROW_START
    local tx = me.x + ux * ARROW_TIP
    local tz = me.z + uz * ARROW_TIP
    local bx = tx - ux * ARROW_HEAD
    local bz = tz - uz * ARROW_HEAD

    return {
        shaft = {
            from = { x = sx, y = y, z = sz },
            to = { x = tx, y = y, z = tz },
        },
        head = {
            { from = { x = tx, y = y, z = tz }, to = { x = bx + px * ARROW_HEAD_WIDTH, y = y, z = bz + pz * ARROW_HEAD_WIDTH } },
            { from = { x = tx, y = y, z = tz }, to = { x = bx - px * ARROW_HEAD_WIDTH, y = y, z = bz - pz * ARROW_HEAD_WIDTH } },
        },
    }
end

-- The add-on's distance words: one decimal under ten metres, whole
-- numbers after.
local function distance_text(distance)
    if distance < 10 then
        return ('%.1f meters'):format(distance)
    end

    return ('%d meters'):format(math.floor(distance + 0.5))
end

-- The colour and the word for a distance, nils past the last band.
local function proximity(distance)
    local shown = math.floor(distance + 0.5)

    for _, band in ipairs(PROXIMITY) do
        if shown <= band[1] then
            return band[2], band[3]
        end
    end

    return nil, nil
end

-- The zone's name as the game resources give it, or its id.
local function zone_name(id)
    local ok, name = pcall(res.zone, id)

    if ok and type(name) == 'string' and name ~= '' then
        return name
    end

    return '#' .. tostring(id)
end

-- The state everything reads ----------------------------------------------------------------

-- The target's entry and next step, the NPC it waits for -- loaded near
-- the player, or the spot the game data keeps it at -- and what the
-- window and the world show for it. The statuses are the add-on's:
--   found   loaded near the player: the live distance
--   known   not loaded, a fixed position in this zone: the distance to it
--   other   the NPC is in another zone
--   nonpc   the step names no NPC we know
--   none    no spot to point at right now
local function compute_state()
    local target = M.GetTarget()

    if target == nil then
        return nil
    end

    local entry = entry_of(target)
    local steps = entry ~= nil and entries.Steps(entry) or {}
    local next_index = entry ~= nil
        and marks.NextStepIndex(target.kind, target.area, target.id, target.name, steps)
        or nil
    local step_text = next_index ~= nil and steps[next_index] or nil

    local state = {
        target = target,
        entry = entry,
        next_index = next_index,
        step_text = step_text,
        status = 'none',
    }

    local npc = find_loaded_npc(entry, step_text)

    if npc ~= nil then
        state.status = 'found'
        state.npc = npc
        state.distance = npc.distance or 0

        return state
    end

    local name = M.FindName(step_text)

    if name == nil then
        state.status = 'nonpc'

        return state
    end

    state.name = name

    local me = player_state()
    local zone = current_zone()

    if me == nil or zone == nil then
        return state
    end

    local known = M.Lookup(name, zone, me)

    if known == nil then
        -- The name has no fixed position anywhere. A step that names
        -- several NPCs ("any Gate Guard: Argus, Cleades, Malduc or
        -- Rashid") may go on to name ones the data does know: point at
        -- the first that stands in the zone the player is in.
        for _, other in ipairs(M.FindAllNames(step_text)) do
            if other ~= name then
                local spot = M.Lookup(other, zone, me)

                if spot ~= nil and spot.zones == nil then
                    name = other
                    known = spot

                    break
                end
            end
        end
    end

    if known == nil then
        -- No named NPC has a spot here: only the loaded mark can point.
        return state
    end

    state.name = name

    if known.zones ~= nil then
        state.status = 'other'
        state.zones = known.zones
    else
        state.status = 'known'
        state.distance = known.distance
        state.point = M.PointOf(known.dx, known.dz)
        -- The spot on the ground the player stands on: the data's height
        -- is not used for the marks, as its way up is not confirmed.
        state.spot = { x = known.x, z = known.z, y = me.y }
        state.arrow = arrow_of(me, known)
    end

    return state
end

-- The window's two live lines: the name and distance, the word on it.
local function window_texts(state)
    if state == nil then
        return '', false, ''
    end

    if state.status == 'found' then
        local colour, msg = proximity(state.distance)

        return ('%s — %s'):format(tostring(state.npc.name), distance_text(state.distance)),
            colour or false, msg or ''
    end

    if state.status == 'known' then
        local colour, msg = proximity(state.distance)

        return ('%s — %s to the %s'):format(
                tostring(state.name), distance_text(state.distance), state.point),
            colour or false, msg or 'From the game data'
    end

    if state.status == 'other' then
        local names = {}

        for _, id in ipairs(state.zones or {}) do
            if #names < 2 then
                names[#names + 1] = zone_name(id)
            end
        end

        return tostring(state.name), false, 'In another zone: ' .. table.concat(names, ', ')
    end

    if state.status == 'nonpc' then
        return '', false, 'This step does not name an NPC.'
    end

    return tostring(state.name or ''), false, 'Not nearby — the mark appears when it is.'
end

-- The label over a mark: the quest or mission the mark serves, not the
-- NPC's own name. The window already gives the NPC's name and distance;
-- the quest name above the mark says which entry it belongs to.
local function mark_label(state)
    local target = state.target

    if target ~= nil and type(target.name) == 'string' and target.name ~= '' then
        return target.name
    end

    return tostring(state.name or '')
end

-- The compass target's mark: green, so it stands out from the yellow
-- the overlay draws over the zone's quest givers.
local MARK_COLOUR = { 90, 235, 120, 200 }
local MARK_LABEL_COLOUR = { 175, 255, 190, 255 }
local MARK_ARROW_COLOUR = { 90, 235, 120, 220 }
-- The label's outline, both mark families: black, so the name reads
-- over any ground.
local OUTLINE = { 0, 0, 0, 200 }

-- The arrow's three strokes on the ground: the shaft, and the head's
-- two coming back from the tip. nil takes them down -- standing on the
-- spot, the ring is underfoot and no arrow is needed.
local function draw_arrow(arrow)
    if type(draw) ~= 'table' then
        return
    end

    if arrow == nil then
        pcall(draw.remove, ARROW_ID)

        for _, id in ipairs(ARROW_HEAD_IDS) do
            pcall(draw.remove, id)
        end

        return
    end

    pcall(draw.line, ARROW_ID, {
        from = arrow.shaft.from,
        to = arrow.shaft.to,
        colour = MARK_ARROW_COLOUR,
    })

    for i, id in ipairs(ARROW_HEAD_IDS) do
        local stroke = arrow.head[i]

        pcall(draw.line, id, {
            from = stroke.from,
            to = stroke.to,
            colour = MARK_ARROW_COLOUR,
        })
    end
end

-- The quest name's size at a distance: the client draws world text at a
-- fixed screen size, so a name that reads at thirty yards stands small
-- beside the NPC. The name grows as the mark comes close -- three times
-- its size at arm's length, back to the default far off -- and the
-- frame handler's live spot keeps the growth smooth.
local LABEL_SIZE_MAX = 3.0

local function label_size(distance)
    local d = tonumber(distance)

    if d == nil then
        return 1.0
    end

    local size = 1.0 + 2.4 / math.max(d, 1.2)

    if size > LABEL_SIZE_MAX then
        size = LABEL_SIZE_MAX
    end

    return size
end

-- The marks: the ring and the quest's name over a loaded NPC; for a
-- fixed spot the same ring and name over the spot itself, plus the
-- arrow ahead of the player pointing at it. All of them go when there
-- is nothing to point at, as the target marker clears its ring.
function M.DrawMark(state)
    -- A build without the world's draw API keeps the journal alive: the
    -- window still reads, only the marks stay away.
    if type(draw) ~= 'table' then
        return
    end

    pcall(draw.remove, RING_ID)
    pcall(draw.remove, LABEL_ID)
    pcall(draw.remove, ARROW_ID)

    for _, id in ipairs(ARROW_HEAD_IDS) do
        pcall(draw.remove, id)
    end

    if state == nil then
        return
    end

    local npc = state.npc

    if state.status == 'found' and npc ~= nil and type(npc.pos) == 'table' then
        local pos = npc.pos
        -- y points down: the ring is lifted a little off the floor, the
        -- name over the head, both by a smaller y.
        local feet = { x = pos.x, y = (pos.y or 0) - 0.1, z = pos.z }
        local head = { x = pos.x, y = (pos.y or 0) - 2.5, z = pos.z }

        pcall(draw.ring, RING_ID, {
            at = feet,
            radius = 1.5,
            colour = MARK_COLOUR,
        })

        pcall(draw.text, LABEL_ID, {
            at = head,
            text = mark_label(state),
            colour = MARK_LABEL_COLOUR,
            outline = OUTLINE,
            size = label_size(state.distance),
        })

        return
    end

    if state.status == 'known' and state.spot ~= nil then
        local spot = state.spot
        -- As over a loaded NPC: y points down, so the ring is lifted off
        -- the floor and the name over the spot by a smaller y.
        local feet = { x = spot.x, y = spot.y - 0.1, z = spot.z }
        local head = { x = spot.x, y = spot.y - 2.5, z = spot.z }

        -- The destination stands marked as a loaded NPC would: ring at
        -- the feet, the quest's name over them -- so the mark says which
        -- entry the spot serves.
        pcall(draw.ring, RING_ID, {
            at = feet,
            radius = 1.5,
            colour = MARK_COLOUR,
        })

        pcall(draw.text, LABEL_ID, {
            at = head,
            text = mark_label(state),
            colour = MARK_LABEL_COLOUR,
            outline = OUTLINE,
            size = label_size(state.distance),
        })

        draw_arrow(state.arrow)
    end
end

-- The window's lines: the target, the step it waits for, the place.
local function build()
    local state = compute_state()
    marked = state

    if state == nil then
        if open then
            ui.close('journal_compass')
            open = false
        end

        return
    end

    local target = state.target
    local entry = state.entry
    local lines = { { text = target.name, tone = 'gold' } }

    if state.next_index ~= nil then
        for _, line in ipairs(entries.Wrap(('%d. %s'):format(state.next_index, state.step_text), WRAP_WIDTH)) do
            lines[#lines + 1] = { text = line, tone = 'muted' }
        end
    elseif entry == nil then
        lines[#lines + 1] = { text = '(not in the database any more)', tone = 'muted' }
    else
        lines[#lines + 1] = { text = 'No steps left to wait for.', tone = 'muted' }
    end

    if entry ~= nil and type(entry.loc) == 'string' and entry.loc ~= '' then
        lines[#lines + 1] = { text = entry.loc, tone = 'muted' }
    end

    local npc_text, npc_colour, msg = window_texts(state)

    -- The mark stands with the window, not only with the tick.
    M.DrawMark(state)

    ui.window('journal_compass', {
        title = 'Journal compass',
        width = WIDTH,
        hud = true,
        help = 'The NPC the chosen entry waits for: the distance here, the mark over it. Done ticks its step off; Clear stops pointing.',
        elements = {
            { type = 'lines', id = 'c_info', lines = lines },
            { type = 'text', id = 'c_npc', text = npc_text, colour = npc_colour },
            { type = 'text', id = 'c_msg', dim = true, text = msg },
            { type = 'buttons', id = 'c_actions', items = { 'Done', 'Open', 'Clear' } },
        },
    })

    -- ui.window builds the window and leaves it shut: new windows open
    -- closed, so the show is what puts it on screen.
    ui.show('journal_compass')

    open = true
end

-- The live lines, as the NPC moves or the player walks: the two text
-- elements in place (the lines element is rebuilt with the window when
-- the step changes).
local function refresh_lines(state)
    local npc_text, npc_colour, msg = window_texts(state)

    ui.update('journal_compass', 'c_npc', { text = npc_text, colour = npc_colour })
    ui.update('journal_compass', 'c_msg', { text = msg })
end

-- Quest NPCs of the zone: every quest giver of a quest the player has
-- neither started nor finished, marked the way the compass marks its
-- target -- a ring at the feet and the quest's name over it -- but in
-- yellow, against the compass target's green, so the two never read as
-- one. The toggle lives in the journal window and the //journal
-- questmarks command; the marks stand with the world while it is on, as
-- the compass's do with its window shut.
local quest_marks = false
local quest_mark_keys = {}
-- The marks the overlay stands now, by key: the spot they were drawn
-- at, the giver's quest, and the entity's id when the game has her
-- loaded -- the frame handler follows the loaded ones between ticks.
local quest_current = {}

local QM_RING = 'journal_qmark_ring_'
local QM_LABEL = 'journal_qmark_label_'
-- Yellow against the compass target's green.
local QM_COLOUR = { 255, 220, 40, 200 }
local QM_LABEL_COLOUR = { 255, 235, 120, 255 }

-- The quests the overlay marks: the ones still to come. The under-way
-- and the finished stay away -- the compass and the tracker carry those.
-- One line to widen.
local function quest_mark_wanted(status)
    return status == 'not_started'
end

-- A quest the player can actually take right now. Most have no
-- prerequisite; the rest name one quest that must be finished first, and
-- until it is the giver has nothing to hand over. A prereq that is not a
-- single quest name -- a mission gate, a fame or level line, an "A / B"
-- list, free text -- cannot be checked against the log, so it never
-- blocks; the mark stands as it always did. The name index is static
-- data; the prereq's status is read live, so it never goes stale.

local quest_name_index = nil

local function build_quest_name_index()
    if quest_name_index ~= nil then
        return quest_name_index
    end

    local index = {}

    for _, quest in ipairs(tracker.GetQuestList()) do
        local name = quest.name

        if type(name) == 'string' and quest.tracker_area ~= nil
            and quest.tracker_id ~= nil then
            local key = normalize(name:gsub('^%s+', ''):gsub('%s+$', ''))

            if index[key] == nil then
                index[key] = { area = quest.tracker_area, id = quest.tracker_id }
            end
        end
    end

    quest_name_index = index

    return index
end

local function quest_available(quest)
    local pre = quest.prereq

    if type(pre) ~= 'string' then
        return true
    end

    pre = normalize(pre:gsub('^%s+', ''):gsub('%s+$', ''))

    if pre == '' then
        return true
    end

    local target = build_quest_name_index()[pre]

    if target == nil then
        return true
    end

    return tracker.GetQuestStatus(target.area, target.id) == 'completed'
end

-- The mark's key: the name normalised and made safe for a draw id.
local function mark_key(name)
    return (normalize(name):gsub('[^%w]', '_'))
end

-- Every mark drawn so far goes.
local function clear_quest_marks()
    if type(draw) == 'table' then
        for key in pairs(quest_mark_keys) do
            pcall(draw.remove, QM_RING .. key)
            pcall(draw.remove, QM_LABEL .. key)
        end
    end

    quest_mark_keys = {}
    quest_current = {}
end

-- The NPC the compass marks in the world right now, normalised, so the
-- overlay does not double-mark it. Only the states that draw a mark.
local function compass_marked_npc()
    if marked == nil then
        return nil
    end

    if marked.status == 'found' and marked.npc ~= nil then
        return mark_key(marked.npc.name or '')
    end

    if marked.status == 'known' and marked.name ~= nil then
        return mark_key(marked.name)
    end

    return nil
end

local function draw_quest_marks()
    if type(draw) ~= 'table' then
        return
    end

    local me = player_state()
    local zone = current_zone()

    if me == nil or zone == nil then
        clear_quest_marks()
        return
    end

    -- The givers of the quests still to come, by key: one pass over the
    -- quest list collects them, so the half-second pass never walks the
    -- same NPC twice. The mark carries the giver's quest name, not the
    -- giver's own -- an NPC can hand out several, and the first one the
    -- player can actually take stands for them; a quest still behind its
    -- prerequisite is not one of them.
    local skip = compass_marked_npc()
    local pending = {}

    for _, quest in ipairs(tracker.GetQuestList()) do
        local npc = quest.npc

        if type(npc) == 'string' and npc ~= '' then
            local key = mark_key(npc)

            if #key >= 3 and pending[key] == nil and key ~= skip then
                if quest_mark_wanted(tracker.GetQuestStatus(quest.tracker_area, quest.tracker_id))
                    and quest_available(quest) then
                    pending[key] = { npc = npc, quest = quest.name }
                end
            end
        end
    end

    -- The loaded NPCs, by name: the spot the game has them at.
    local ok, entities = pcall(game.entities, { kinds = { 'npc' } })

    if not ok or type(entities) ~= 'table' then
        entities = {}
    end

    local loaded = {}

    for _, e in ipairs(entities) do
        local ek = mark_key(e.name or '')

        if ek ~= '' and loaded[ek] == nil and type(e.pos) == 'table' then
            loaded[ek] = e
        end
    end

    -- The spot of each giver: where the game has it loaded, or where the
    -- data keeps it in this zone. The label is the giver's quest.
    local current = {}

    for key, info in pairs(pending) do
        local e = loaded[key]
        local spot

        if e ~= nil then
            spot = { x = e.pos.x or 0, y = e.pos.y or 0, z = e.pos.z or 0 }
        else
            local found = M.Lookup(info.npc, zone, me)

            if found ~= nil and found.zones == nil then
                spot = { x = found.x, y = me.y, z = found.z }
            end
        end

        if spot ~= nil then
            -- The distance the name is drawn at: the game's own figure
            -- for a loaded giver, the ground distance for a fixed spot.
            local dist

            if e ~= nil then
                dist = e.distance
            else
                local dx = spot.x - me.x
                local dz = spot.z - me.z
                dist = math.sqrt(dx * dx + dz * dz)
            end

            current[key] = {
                pos = spot,
                name = info.quest,
                ent = e ~= nil and e.id or nil,
                dist = dist,
            }
        end
    end

    local drawn = {}

    for key, info in pairs(current) do
        local pos = info.pos

        pcall(draw.ring, QM_RING .. key, {
            at = { x = pos.x, y = pos.y - 0.1, z = pos.z },
            radius = 1.5,
            colour = QM_COLOUR,
        })

        pcall(draw.text, QM_LABEL .. key, {
            at = { x = pos.x, y = pos.y - 2.5, z = pos.z },
            text = tostring(info.name),
            colour = QM_LABEL_COLOUR,
            outline = OUTLINE,
            size = label_size(info.dist),
        })

        drawn[key] = true
    end

    -- The marks an earlier pass left and this one does not want go.
    for key in pairs(quest_mark_keys) do
        if drawn[key] == nil then
            pcall(draw.remove, QM_RING .. key)
            pcall(draw.remove, QM_LABEL .. key)
        end
    end

    quest_mark_keys = drawn
    quest_current = current
end

-- The half-second tick: the marks always (a target keeps pointing with
-- the window shut), the window's lines when it stands.
local function tick()
    local state = compute_state()
    marked = state

    M.DrawMark(state)

    if quest_marks then
        draw_quest_marks()
    end

    if open and state ~= nil then
        refresh_lines(state)
    end
end

-- The marks that follow moving things, every frame: the arrow turns
-- with the player, the compass's ring follows its NPC, the overlay's
-- rings follow the givers. Half a second of ticks would throw the
-- arrow a few yards off the character's feet and leave the rings
-- behind a walking NPC; the frame reads the live spot -- game.player
-- for our own, game.entity by id for the marked ones -- while the
-- tick decides what stands. A build without the world's draw API keeps
-- the journal alive: the window still reads, only the marks stay away.
events.on('frame', function()
    if type(draw) ~= 'table' then
        return
    end

    local state = marked

    if state ~= nil then
        if state.status == 'known' and state.spot ~= nil then
            -- game.player is the cheap way to where we are: no entity
            -- scan.
            local ok, player = pcall(game.player)

            if ok and type(player) == 'table' and type(player.pos) == 'table' then
                local me = {
                    x = player.pos.x or 0,
                    y = player.pos.y or 0,
                    z = player.pos.z or 0,
                }
                local dx = state.spot.x - me.x
                local dz = state.spot.z - me.z
                local distance = math.sqrt(dx * dx + dz * dz)

                draw_arrow(arrow_of(me, { dx = dx, dz = dz, distance = distance }))
            end
        elseif state.status == 'found' and state.npc ~= nil and state.npc.id ~= nil then
            -- The ring and the name follow the NPC as it walks, by the
            -- entity's id; when it is gone the tick takes the mark down.
            local ok, e = pcall(game.entity, state.npc.id)

            if ok and type(e) == 'table' and type(e.pos) == 'table' then
                local pos = e.pos
                -- As DrawMark draws it: y points down, the ring is
                -- lifted off the floor, the name over the head.
                pcall(draw.ring, RING_ID, {
                    at = { x = pos.x or 0, y = (pos.y or 0) - 0.1, z = pos.z or 0 },
                    radius = 1.5,
                    colour = MARK_COLOUR,
                })

                pcall(draw.text, LABEL_ID, {
                    at = { x = pos.x or 0, y = (pos.y or 0) - 2.5, z = pos.z or 0 },
                    text = mark_label(state),
                    colour = MARK_LABEL_COLOUR,
                    outline = OUTLINE,
                    size = label_size(e.distance),
                })
            end
        end
    end

    -- The overlay's rings follow the loaded givers as they walk, by the
    -- entity ids the tick recorded; a giver the data keeps is standing
    -- still and needs no follow.
    if quest_marks then
        for key, info in pairs(quest_current) do
            if info.ent ~= nil then
                local ok, e = pcall(game.entity, info.ent)

                if ok and type(e) == 'table' and type(e.pos) == 'table' then
                    local pos = e.pos

                    pcall(draw.ring, QM_RING .. key, {
                        at = { x = pos.x or 0, y = (pos.y or 0) - 0.1, z = pos.z or 0 },
                        radius = 1.5,
                        colour = QM_COLOUR,
                    })

                    pcall(draw.text, QM_LABEL .. key, {
                        at = { x = pos.x or 0, y = (pos.y or 0) - 2.5, z = pos.z or 0 },
                        text = tostring(info.name),
                        colour = QM_LABEL_COLOUR,
                        outline = OUTLINE,
                        size = label_size(e.distance),
                    })
                end
            end
        end
    end
end)

function M.Open()
    build()
end

-- Rebuilds when open, after the target or a step moved.
function M.Refresh()
    if open then
        build()
    end
end

function M.Close()
    if open then
        ui.close('journal_compass')
        open = false
    end
end

-- Toggle from /journal compass: the window stands with the HUD while a
-- target is set.
function M.Toggle()
    if M.GetTarget() == nil then
        chat.add('Journal: set the compass from a quest or mission sheet first.')
        return
    end

    if open then
        M.Close()
    else
        M.Open()
    end
end

function M.IsOpen()
    return open
end

-- Ticks off the step the target waits for: the window's Done button and
-- the //journal done command both come here. The tracker window and the
-- sheet read the same checklist, so they follow the tick.
function M.MarkStepDone()
    local target = M.GetTarget()

    if target == nil then
        return false, 'set the compass from a quest or mission sheet first'
    end

    local entry = entry_of(target)

    if entry == nil then
        return false, ('"%s" is not in the database any more'):format(tostring(target.name))
    end

    local steps = entries.Steps(entry)
    local next_index = marks.NextStepIndex(target.kind, target.area, target.id, target.name, steps)

    if next_index == nil then
        if #steps > 0 then
            return false, ('"%s" has all its steps ticked already'):format(tostring(target.name))
        end

        return false, ('"%s" has no steps recorded'):format(tostring(target.name))
    end

    marks.ToggleMark(target.kind, target.area, target.id, target.name, next_index)

    -- The windows that read the checklist follow: this one shows the
    -- step that comes next, the tracker and the sheet the ticks.
    M.Refresh()
    require('pinned').Refresh()
    require('browse').Refresh()

    return true, { index = next_index, text = steps[next_index], name = target.name }
end

-- The journal window's third toggle: the quest-NPC overlay on or off.
-- The marks stand with the world while it is on, as the compass's do
-- with its window shut; the flag itself is a session one, as the
-- windows' are.
function M.ToggleQuestMarks()
    quest_marks = not quest_marks

    if quest_marks then
        draw_quest_marks()
    else
        clear_quest_marks()
    end
end

function M.QuestMarksEnabled()
    return quest_marks
end

-- The window's buttons: Done ticks the step off, Open shows the entry's
-- sheet, Clear stops the compass. The window's own close button follows
-- too: the marks keep pointing with the window shut, and the flag
-- follows the window.
ui.on('journal_compass', function(_, e)
    if e.kind == 'close' then
        open = false
        return
    end

    if e.kind ~= 'press' or e.id ~= 'c_actions' then
        return
    end

    if e.index == 1 then
        -- Done: tick off the step the entry waits for, as //journal
        -- done does. The window moving on is the feedback; a refusal
        -- speaks in the chat.
        local ok, why = M.MarkStepDone()

        if not ok then
            chat.add('Journal: ' .. tostring(why))
        end
    elseif e.index == 2 then
        -- The sheet's opener lives in browse; asked for lazily so the
        -- require graph stays acyclic.
        local browse = require('browse')
        local target = M.GetTarget()

        if target ~= nil then
            browse.OpenSheet(target.kind, target.area, target.id, target.name)
        end
    elseif e.index == 3 then
        M.ClearTarget()
    end
end)

timer.every(TICK, tick)

return M