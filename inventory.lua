-- Journal for vana-client (XIFO) -- the items the player holds, by name.
--
-- The add-on's inventory.lua read the game's item tables with Ashita's
-- resource manager; here game.items and res.item do the same job. The
-- counts feed the quest item alerts and the step marks.

local M = {}

-- The bags the add-on's inventory watched (its CONTAINERS list): the
-- inventory, the Mog Safe, Storage, the Locker, the Satchel, the Sack,
-- the Case, the Wardrobe, Safe 2 and Wardrobes 2 to 8. Temporary items
-- (bag 3) are not a home for quest items.
local BAGS = { 0, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11, 12 }

local dirty = true
local counts = nil

-- Names match case-insensitively, with runs of spaces folded.
local function normalise(name)
    return tostring(name):lower():gsub('[%c%s]+', ' ')
end

M.Normalise = normalise

local function rebuild()
    local result = {}

    for _, bag in ipairs(BAGS) do
        -- game.items raises in the lobby; the counts are simply empty.
        local ok, items = pcall(game.items, bag)

        if ok and type(items) == 'table' then
            for _, item in ipairs(items) do
                local record = res.item(item.id)
                local name = record and record.name

                if name then
                    local k = normalise(name)
                    result[k] = (result[k] or 0) + (tonumber(item.count) or 1)
                end
            end
        end
    end

    counts = result
    dirty = false
end

-- The bags changed (item_add, item_remove, item_change): rebuild on the
-- next Count.
function M.Invalidate()
    dirty = true
end

-- How many of an item the player holds, in every watched bag.
function M.Count(name)
    if name == nil or name == '' then
        return 0
    end

    if dirty then
        rebuild()
    end

    return counts[normalise(name)] or 0
end

-- How many the player holds of the `need` a quest wants.
function M.Have(name, need)
    local have = M.Count(name)
    need = tonumber(need) or have

    return have, math.min(have, need)
end

return M