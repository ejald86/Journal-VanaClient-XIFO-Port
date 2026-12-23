-- Offline tests for the Journal mod against stand-ins for the client's APIs.
--
--   lua tests/test_journal.lua                  (Lua 5.4 or later, from the repository root)
--
-- The mod's own require resolves inside its folder, as the client does, so
-- the data files load for real: the tests run against the quest and mission
-- data the player will see.

local passed, failed = 0, 0
local function check(name, ok, detail)
  if ok then passed = passed + 1 else failed = failed + 1; io.write("FAIL ", name, detail and (": " .. tostring(detail)) or "", "\n") end
end

-- The client's APIs, as stand-ins ------------------------------------------------

local moddir = ""
local loaded_modules = {}

-- require: the mod's files, dots and slashes alike, loaded once (as the
-- client's require does).
require = function(name)
  if loaded_modules[name] ~= nil then return loaded_modules[name] end
  local path = moddir .. (name:gsub('%.', '/')) .. '.lua'
  local chunk = assert(loadfile(path), 'cannot load ' .. path)
  local m = chunk()
  loaded_modules[name] = m
  return m
end

local setting_values = { tracker = true, alerts = true, not_started = true, language = 'English' }
settings = {
  get = function(k) return setting_values[k] end,
  set = function(k, v) setting_values[k] = v end,
}

local said = {}
chat = { add = function(s) said[#said + 1] = s end }

local cmds = {}
commands = { register = function(n, f) cmds[n] = f end, is_game = function() return false end, run = function() end }

local ev = {}
events = { on = function(name, f) ev[name] = f end, off = function() end }

local timers = {}
timer = {
  every = function(sec, f) timers[#timers + 1] = f; return #timers end,
  after = function(sec, f) timers[#timers + 1] = f; return #timers end,
  cancel = function() end,
}

local windows, uihandlers, updates, opened = {}, {}, {}, {}
ui = {
  window = function(id, spec) windows[id] = spec end,
  on = function(id, f) uihandlers[id] = f end,
  update = function(id, el, v) updates[id .. '/' .. el] = v end,
  open = function(id) opened[id] = true end,
  show = function(id) opened[id] = true end,
  close = function(id) opened[id] = nil end,
  is_open = function(id) return opened[id] == true end,
  get = function(id, el) return { text = '' } end,
}

-- The world's marks, as stand-ins: what the compass drew, read back.
local drawn = {}
draw = {
  ring = function(id, spec) drawn[id] = { kind = 'ring', spec = spec } end,
  text = function(id, spec) drawn[id] = { kind = 'text', spec = spec } end,
  line = function(id, spec) drawn[id] = { kind = 'line', spec = spec } end,
  remove = function(id) drawn[id] = nil end,
  clear = function() for k in pairs(drawn) do drawn[k] = nil end end,
}

local packet_hooks = {}
packets = { on_in = function(id, f) packet_hooks[id] = f end }

local saves = 0
storage = {
  character = {},
  account = {},
  save = function() saves = saves + 1 end,
}

-- The game state the mod seeds from: three San d'Oria quests, two under
-- way. The names are the data files' own.
local game_quests_data = {
  [0] = {
    { name = "A Sentry's Peril", current = true, completed = false },
    { name = 'Rosel the Armorer', current = true, completed = false },
    { name = 'The Seamstress', current = true, completed = false },
  },
}
local game_items = {}
local res_names = { [4096] = 'Sheepskin' }
local res_zone_names = { [105] = "Southern San d'Oria", [230] = "Southern San d'Oria" }

game = {
  quests = function()
    if game_quests_data == nil then error('game state is not available here') end
    return game_quests_data
  end,
  -- 230 is Southern San d'Oria, as the client's own zone table has it:
  -- the compass reads the player's zone from here.
  zone = function() return 230 end,
  player = function() return { name = 'Test', main_level = 50, main_job = 1 } end,
  items = function(bag) return game_items[bag] or {} end,
}

-- The NPCs the world holds, as stand-ins: the compass matches their names
-- against the step text, and reads the distance the client keeps.
local game_entities = {}

-- The player as the client's entity list keeps it: the compass reads the
-- spot and the heading from here (the client lists the player first).
-- Stands 45 metres north of Balasiel's fixed spot in Southern San d'Oria.
local player_entity = {
  name = 'Test', kind = 'player', heading = 0, distance = 0,
  pos = { x = -138.33, y = -10.8, z = 20.76 },
}

game.entities = function(opts)
  if opts ~= nil and type(opts.kinds) == 'table' and opts.kinds[1] == 'player' then
    return { player_entity }
  end
  return game_entities
end

-- The compass's frame handler reads the player's spot from here, as the
-- client's game.player does.
game.player = function() return player_entity end

res = {
  item = function(id) return res_names[id] and { id = id, name = res_names[id] } end,
  zone = function(id) return res_zone_names[id] end,
}

-- A 0x056 record: the 4-byte header, the body from offset 4, the Port at
-- 0x24 (the offsets count from byte 0, as the client's packets do).
local function record(port, body)
  local data = string.pack('<I2I2', 0x56, 0x28) .. (body or '')
  while #data < 0x28 do data = data .. string.char(0) end
  return data:sub(1, 0x24) .. string.pack('<I4', port) .. data:sub(0x29)
end

local function feed(port, body)
  packet_hooks[0x056]({ id = 0x056, data = record(port, body) })
end

-- The mod ---------------------------------------------------------------------------------

dofile("init.lua")
local J = JOURNAL
local tracker = J.tracker
local entries = J.entries

-- The data files ---------------------------------------------------------------------------
--
-- The era filter (data/era.lua) hides everything after ToAU: seven mission
-- lines and 466 of the data's 537 quests.

check("the mission data loads", #tracker.GetMissionAreas() >= 7, #tracker.GetMissionAreas())
check("the quest data loads", #tracker.GetQuestList() > 400, #tracker.GetQuestList())

-- The era: nothing from Wings of the Goddess and later gets in.
check("the era hides the post-ToAU mission lines",
    tracker.GetMission('wotg', 1) == nil and tracker.GetMission('adoulin', 1) == nil
    and tracker.GetMission('tvr', 1) == nil)
check("the era hides the post-ToAU quest categories",
    tracker.GetQuestArea('crystal_war') ~= nil and #tracker.GetQuestArea('crystal_war') == 0)
check("the era hides the late quest ids", tracker.GetQuest('other', 'oth_mul_records_of_eminence') == nil)
check("the era hides the Wings of the Goddess quests filed under old areas",
    tracker.GetQuest('bastok', 'bsz_mw_too_many_chefs') == nil
    and tracker.GetQuest('windurst', 'wq_wt_babban_ny_mheillea') == nil)
check("the era keeps the ToAU line", #tracker.GetMissionArea('toau') > 0)
check("the browsing lists match the era", #entries.QuestAreas() == 7 and #entries.MissionAreas() == 7,
    #entries.QuestAreas() .. '/' .. #entries.MissionAreas())

local sentry = tracker.GetQuest('sandoria', "sdz_ss_sentrys_peril")
check("a quest is found by its id", sentry ~= nil and sentry.name == "A Sentry's Peril")
check("a quest's steps are there", sentry and #sentry.steps == 4, sentry and #sentry.steps)
check("a quest knows its zone", sentry and sentry.zone == "Southern San d'Oria", sentry and sentry.zone)

local bat_hunt = tracker.GetMission('sandoria', 1)
check("a mission is found by its id", bat_hunt ~= nil and bat_hunt.name == 'Bat Hunt', bat_hunt and bat_hunt.name)
check("a mission's steps are there", bat_hunt and type(bat_hunt.steps) == 'table' and #bat_hunt.steps > 0)

-- The login: the state seeds from what the client holds ---------------------------------------

ev.load()

check("the packet hook is registered", packet_hooks[0x056] ~= nil)
check("the seeded quest is under way", tracker.GetQuestStatus('sandoria', 2) == 'active')
check("the seed left the others alone", tracker.GetQuestStatus('sandoria', 0) == 'active')
check("an unknown quest is not started", tracker.GetQuestStatus('sandoria', 200) == 'not_started')
check("the tracker window opens at the login", opened.journal_tracker == true)

-- The packets: the server's logs, as the add-on parses them -----------------------------------

-- 0x0050: the San d'Oria quest log, current. Bit 5 is The Seamstress (tracker_id 5);
-- the seed already put it there, so the packet replaces the set: bit 0 only.
feed(0x0050, string.char(0x01) .. string.rep(string.char(0), 31))
check("the packet sets the quest log", tracker.GetQuestStatus('sandoria', 0) == 'active')
check("the packet replaces the seeded set", tracker.GetQuestStatus('sandoria', 2) == 'not_started')

-- 0x00D0: the mission completions of the three nations and Zilart. Sandoria
-- mission 1 (Bat Hunt) is bit 1, so the first body byte is 0x02.
feed(0x00D0, string.char(0x02) .. string.rep(string.char(0), 31))
check("the packet completes a mission", tracker.GetMissionStatus('sandoria', 1) == 'completed')
check("another mission is not completed", tracker.GetMissionStatus('sandoria', 2) == 'not_started')

-- 0xFFFF: the nation mission state. Nation 0 (San d'Oria), mission 5
-- (Journey Abroad) under way: the leg logic shows it active.
feed(0xFFFF, string.pack('<i4i4', 0, 5) .. string.rep(string.char(0), 24))
check("the nation packet sets the current mission", tracker.GetMissionStatus('sandoria', 5) == 'active')

-- A short record is ignored, not fatal.
packet_hooks[0x056]({ id = 0x056, data = string.rep(string.char(0), 10) })
check("a short record changes nothing", tracker.GetMissionStatus('sandoria', 1) == 'completed')

-- The state is kept between sessions -----------------------------------------------------------

for _, f in ipairs(timers) do f() end
check("the state is saved for the next session", type(storage.character.journal_state) == 'table')
check("the saved state holds the mission", storage.character.journal_state
  and type(storage.character.journal_state.mission) == 'table')

-- The alerts: nothing said twice, nothing said before it is news -------------------------------

-- The first poll is quiet: everything completed before the Journal was
-- ever run is not news.
for _, f in ipairs(timers) do f() end
local before = #said
check("the first poll is quiet", #said == before)

-- Rosel the Armorer (tracker_id 2) completes: 0x0090, the San d'Oria
-- quest log completed, bit 2.
feed(0x0090, string.char(0x04) .. string.rep(string.char(0), 31))
check("the quest is completed", tracker.GetQuestStatus('sandoria', 2) == 'completed')
for _, f in ipairs(timers) do f() end
local found = false
for i = before + 1, #said do
  if said[i]:find('quest complete: Rosel the Armorer', 1, true) then found = true end
end
check("the completion is announced", found)
local ros_lines = 0
for i = 1, #said do
  if said[i]:find('quest complete: Rosel the Armorer', 1, true) then ros_lines = ros_lines + 1 end
end
for _, f in ipairs(timers) do f() end
local ros_after = 0
for i = 1, #said do
  if said[i]:find('quest complete: Rosel the Armorer', 1, true) then ros_after = ros_after + 1 end
end
check("the completion is announced once", ros_lines == 1, ros_lines)
check("the completion is not announced twice", ros_after == ros_lines, ros_after)

-- The zone alert: quests under way in the zone just entered. The Seamstress
-- is under way (the seed put it there and the 0x0050 packet did not remove
-- it... it did: bit 5 is not set. Put it back with the packet.)
feed(0x0050, string.char(0x21) .. string.rep(string.char(0), 31))
J.alerts.OnZone(105)
local zone_line = said[#said]
check("the zone alert names the quest under way",
  zone_line and zone_line:find('quests under way here', 1, true)
  and zone_line:find("A Sentry's Peril", 1, true), zone_line)

-- The item alert: the item a quest under way wants, gathered.
game_items[0] = { { id = 4096, count = 3, slot = 1 } }
local sheepskin_lines = 0
for i = 1, #said do
  if said[i]:find('Sheepskin', 1, true) then sheepskin_lines = sheepskin_lines + 1 end
end
ev.item_add(0, 1, 4096, 3)
local item_line = said[#said]
check("the item alert names the quest", item_line
  and item_line:find('Sheepskin', 1, true)
  and item_line:find('The Seamstress', 1, true), item_line)
ev.item_add(0, 2, 4096, 1)
local sheepskin_after = 0
for i = 1, #said do
  if said[i]:find('Sheepskin', 1, true) then sheepskin_after = sheepskin_after + 1 end
end
check("the item is not announced twice", sheepskin_after == sheepskin_lines + 1,
  sheepskin_lines .. ' -> ' .. sheepskin_after)

-- The checklist, the pins and the notes ------------------------------------------------------------

check("a step can be ticked off", J.marks.ToggleMark('mission', 'sandoria', 1, 'Bat Hunt', 1) == true)
check("the tick is there", J.marks.IsMarked('mission', 'sandoria', 1, 'Bat Hunt', 1))
check("the tick is kept", J.marks.IsMarked('mission', 'sandoria', 1, 'Bat Hunt', 1))
check("a step can be unticked", J.marks.ToggleMark('mission', 'sandoria', 1, 'Bat Hunt', 1) == false)
check("the next step is the first", J.marks.NextStepIndex('mission', 'sandoria', 1, 'Bat Hunt', { 'a', 'b' }) == 1)
J.marks.ToggleMark('mission', 'sandoria', 1, 'Bat Hunt', 1)
check("the next step moves on", J.marks.NextStepIndex('mission', 'sandoria', 1, 'Bat Hunt', { 'a', 'b' }) == 2)
J.marks.ClearMarks('mission', 'sandoria', 1, 'Bat Hunt')
check("clearing empties it", not J.marks.IsMarked('mission', 'sandoria', 1, 'Bat Hunt', 1))

check("an entry can be pinned", J.marks.AddPin('quest', 'sandoria', 'sdz_ss_the_seamstress', 'The Seamstress'))
check("the pin is found", J.marks.FindPin('quest', 'sandoria', 'sdz_ss_the_seamstress', 'The Seamstress') == 1)
check("a pin is not doubled", not (J.marks.AddPin('quest', 'sandoria', 'sdz_ss_the_seamstress', 'The Seamstress')))
for i = 1, 10 do J.marks.AddPin('mission', 'sandoria', i, 'M' .. i) end
check("the tracker is full at eight", #J.marks.Pins() == J.marks.MAX_PINS)
J.marks.RemovePin(1)
check("a pin can be removed", J.marks.FindPin('quest', 'sandoria', 'sdz_ss_the_seamstress', 'The Seamstress') == nil)

check("a note can be kept", J.marks.SetNote('quest', 'sandoria', 'sdz_ss_the_seamstress', 'The Seamstress', '  ask Hanaa Punaa  '))
check("the note is there", J.marks.GetNote('quest', 'sandoria', 'sdz_ss_the_seamstress', 'The Seamstress') == 'ask Hanaa Punaa')
check("an empty note removes it", J.marks.SetNote('quest', 'sandoria', 'sdz_ss_the_seamstress', 'The Seamstress', '')
  and J.marks.GetNote('quest', 'sandoria', 'sdz_ss_the_seamstress', 'The Seamstress') == '')

-- The windows ------------------------------------------------------------------------------------

J.browse.Open(1)
check("the journal window is built", windows.journal ~= nil and opened.journal)
local has_tabs, has_entries = false, false
for _, el in ipairs(windows.journal.elements) do
  if el.type == 'tabs' and el.id == 'pages' then has_tabs = true end
  if el.type == 'list' and el.id == 'entries' then has_entries = true end
end
check("it has the mission and quest pages", has_tabs and has_entries)

-- The toggle row: the tracker and the compass, one click away, as the
-- //journal tracker and //journal compass commands are. The login test
-- above left the tracker standing, so its label says hide.
local toggles_el
for _, el in ipairs(windows.journal.elements) do
  if el.type == 'buttons' and el.id == 'toggles' then toggles_el = el end
end
check("the window carries the toggle row",
  toggles_el ~= nil and #toggles_el.items == 3
  and toggles_el.items[1] == 'Tracker: hide'
  and toggles_el.items[2] == 'Compass: show'
  and toggles_el.items[3] == 'Quest marks: show')

uihandlers.journal('journal', { kind = 'press', id = 'toggles', index = 1 })
check("the tracker button closes the standing tracker",
  opened.journal_tracker == nil)
local toggles_after
for _, el in ipairs(windows.journal.elements) do
  if el.id == 'toggles' then toggles_after = el end
end
check("and its label turns to show",
  toggles_after ~= nil and toggles_after.items[1] == 'Tracker: show')

uihandlers.journal('journal', { kind = 'press', id = 'toggles', index = 1 })
check("the tracker button opens it again",
  opened.journal_tracker == true)

-- The compass toggle with no target set says so in the chat, as the
-- //journal compass command does.
uihandlers.journal('journal', { kind = 'press', id = 'toggles', index = 2 })
check("the compass button asks for a target when none is set",
  opened.journal_compass == nil
  and said[#said] ~= nil and said[#said]:find('set the compass', 1, true) ~= nil)

uihandlers.journal('journal', { kind = 'select', id = 'entries', index = 1 })
check("choosing a mission opens its sheet", windows.journal_sheet ~= nil and opened.journal_sheet)
local sheet_title = windows.journal_sheet.title
check("the sheet is the mission", sheet_title == 'Smash the Orcish Scouts', sheet_title)

uihandlers.journal_sheet('journal_sheet', { kind = 'select', id = 's_list', index = 1 })
check("ticking a step from the sheet marks it",
  J.marks.IsMarked('mission', 'sandoria', 0, 'Smash the Orcish Scouts', 1))
uihandlers.journal_sheet('journal_sheet', { kind = 'select', id = 's_list', index = 1 })
check("ticking again unticks it",
  not J.marks.IsMarked('mission', 'sandoria', 0, 'Smash the Orcish Scouts', 1))

-- The step rows wrap: the window is as wide as its widest list cell, so a
-- long step takes several rows rather than stretching the sheet. "A Squire's
-- Test II" is the sheet from the screenshot: 6 steps, the longest 218 chars.
J.browse.OpenSheet('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II")
local step_rows
for _, el in ipairs(windows.journal_sheet.elements) do
  if el.id == 's_list' then step_rows = el.rows end
end
check("a long step wraps over several rows", step_rows ~= nil and #step_rows > 6,
  step_rows and #step_rows)
local wide = 0
for _, r in ipairs(step_rows or {}) do
  for _, c in ipairs(r.cells) do
    if #c > wide then wide = #c end
  end
end
check("no step cell runs past the wrap", wide <= 60, wide)
check("a continuation row carries no marker",
  step_rows ~= nil and step_rows[2] ~= nil and step_rows[2].cells[1] == '')
uihandlers.journal_sheet('journal_sheet', { kind = 'select', id = 's_list', index = 3 })
check("a click on a wrapped row ticks its step",
  J.marks.IsMarked('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II", 2))
uihandlers.journal_sheet('journal_sheet', { kind = 'select', id = 's_list', index = 3 })
check("a click on it again unticks the step",
  not J.marks.IsMarked('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II", 2))

-- The search: only the rows change, the window is not rebuilt.
uihandlers.journal('journal', { kind = 'edit', id = 'search', text = 'Bat Hunt' })
check("the search updates the rows", updates['journal/entries'] ~= nil)
local rows = updates['journal/entries'].rows
check("the search finds the mission", rows and #rows == 1
  and rows[1].cells[2] == 'Bat Hunt', rows and #rows)

-- The tracker window: the pinned entry and its next step. Clear the pins
-- first, so the window shows the one entry that matters here.
for i = #J.marks.Pins(), 1, -1 do J.marks.RemovePin(i) end
J.marks.AddPin('quest', 'sandoria', 'sdz_ss_the_seamstress', 'The Seamstress')
J.pinned.Open()
check("the tracker window is built", windows.journal_tracker ~= nil)
local pin_rows
for _, el in ipairs(windows.journal_tracker.elements) do
  if el.id == 'pins' then pin_rows = el.rows end
end
check("the tracker lists the pin", pin_rows and #pin_rows == 1
  and pin_rows[1].cells[2] == 'The Seamstress', pin_rows and #pin_rows)
uihandlers.journal_tracker('journal_tracker', { kind = 'select', id = 'pins', index = 1 })
uihandlers.journal_tracker('journal_tracker', { kind = 'press', id = 'pins_actions', index = 1 })
check("Done ticks the step off",
  J.marks.IsMarked('quest', 'sandoria', 'sdz_ss_the_seamstress', 'The Seamstress', 1))

-- The tracker's step wraps over rows instead of being cut: the window is
-- as wide as its widest list cell, and a cut step is unreadable. A fresh
-- pin keeps the rows deterministic.
for i = #J.marks.Pins(), 1, -1 do J.marks.RemovePin(i) end
J.marks.AddPin('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II")
J.pinned.Open()
local wrap_rows
for _, el in ipairs(windows.journal_tracker.elements) do
  if el.id == 'pins' then wrap_rows = el.rows end
end
check("the tracker's long step wraps over rows", wrap_rows ~= nil and #wrap_rows >= 2,
  wrap_rows and #wrap_rows)
local widest = 0
for _, r in ipairs(wrap_rows or {}) do
  if #r.cells[3] > widest then widest = #r.cells[3] end
end
check("no tracker cell runs past the wrap", widest <= 40, widest)
check("a continuation row carries no name",
  wrap_rows ~= nil and wrap_rows[2] ~= nil and wrap_rows[2].cells[2] == '')
check("a continuation row's tip keeps the whole step",
  wrap_rows ~= nil and wrap_rows[2] ~= nil and #wrap_rows[2].tip > 60)
uihandlers.journal_tracker('journal_tracker', { kind = 'select', id = 'pins', index = 2 })
uihandlers.journal_tracker('journal_tracker', { kind = 'press', id = 'pins_actions', index = 1 })
check("Done ticks the step of the pin a wrapped row belongs to",
  J.marks.IsMarked('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II", 1))

-- The commands -------------------------------------------------------------------------------------

said = {}
cmds.journal('status')
local status_text = table.concat(said, '\n')
check("the status speaks", status_text:find('quests:', 1, true) and status_text:find('missions:', 1, true), status_text)
said = {}
cmds.journal('nonsense')
check("an unknown order is answered", said[#said] and said[#said]:find('unknown order', 1, true))
cmds.journal('quests')
check("//journal quests opens the journal", opened.journal)

-- The language and the settings ----------------------------------------------------------------------

J.i18n.set_language('es')
check("the language is Spanish", J.i18n.get_language() == 'es')
check("a step with no translation stays English", J.i18n.step('A step that has no translation here.') == 'A step that has no translation here.')
J.i18n.set_language('en')
setting_values.language = 'Spanish'
ev.settings_changed('language', 'Spanish')
check("the setting drives the language", J.i18n.get_language() == 'es')
setting_values.language = 'English'
ev.settings_changed('language', 'English')

-- The level requirement, gated (a synthetic entry: the parser reads the
-- data's own "Lv.60+" wording).
game.player = function() return { name = 'Test', main_level = 50, main_job = 1 } end
local ok, why = J.entries.Available({ kind = 'quest', req = 'Lv.60+', prereq = '' })
check("a level requirement gates a low level", not ok and why:find('Level 60', 1, true), why)
game.player = function() return { name = 'Test', main_level = 70, main_job = 1 } end
ok = J.entries.Available({ kind = 'quest', req = 'Lv.60+', prereq = '' })
check("a met level requirement passes", ok)
-- The level checks are done: the compass sections read the player's
-- spot from game.player, so the stub goes back to the one with the pos.
game.player = function() return player_entity end

-- A prerequisite that is not done gates the quest: among the data's own
-- prerequisite quests, at least one must gate in this state.
local gated, gated_quest, tried = false, nil, 0
for _, quest in ipairs(tracker.GetQuestList()) do
  if type(quest.prereq) == 'string' and quest.prereq ~= '' then
    tried = tried + 1
    local ok2 = J.entries.Available(quest)
    if not ok2 then
      gated, gated_quest = true, quest
      break
    end
  end
end
check("the data gates quests by prerequisite", gated,
  tried .. ' prerequisite quests tried')
check("the gate says what is missing", gated_quest
  and J.entries.RequirementText(gated_quest):find('Requires', 1, true) ~= nil)

-- The frame: the sheet's long passages go in as lines elements — one
-- entry per wrapped line, drawn as lines of one block in either UI (the
-- text element is a single line: the classic page cuts it, the modern one
-- stretches to it) — and the lists carry columns (the modern UI draws a
-- column-less cell unclipped). "A Chocobo Riding Game (Windurst)" carries
-- the longest info line of the in-era data (167 characters).
J.browse.OpenSheet('quest', 'windurst', 'wq_wd_chocobo_riding_game', 'A Chocobo Riding Game (Windurst)')
local sheet_spec = windows.journal_sheet
local info
for _, el in ipairs(sheet_spec.elements) do
  if el.id == 's_info' then info = el end
end
local wrapped, longest = (info and info.lines) or {}, 0
for _, l in ipairs(wrapped) do
  if #l.text > longest then longest = #l.text end
end
check("the sheet's info is a lines element", info ~= nil and info.type == 'lines')
check("the long info line split over several lines", #wrapped >= 3, #wrapped)
check("no line runs past the wrap", longest <= 60, longest)
local empty_line = false
for _, el in ipairs(sheet_spec.elements) do
  if el.type == 'lines' then
    for _, l in ipairs(el.lines) do
      if l.text == '' then empty_line = true end
    end
  end
end
check("an empty section takes no room", not empty_line)
local s_list
for _, el in ipairs(sheet_spec.elements) do
  if el.id == 's_list' then s_list = el end
end
check("the step list has columns", s_list ~= nil and s_list.columns ~= nil)
check("the step rows carry their whole text as a tip",
  s_list ~= nil and s_list.rows ~= nil and s_list.rows[1] ~= nil
  and type(s_list.rows[1].tip) == 'string')
check("the step list reserves no rows it has not got",
  s_list ~= nil and s_list.height <= 12 and s_list.height >= 3,
  s_list and s_list.height)

J.browse.Open(1)
local listed = 0
for _, el in ipairs(windows.journal.elements) do
  if el.type == 'list' and el.columns ~= nil then listed = listed + 1 end
end
check("the journal's lists carry columns", listed == 4, listed)

-- The compass -------------------------------------------------------------------------------
--
-- The compass points at the NPC the chosen entry's current step waits
-- for: the distance in the window, the ring and the name over it in the
-- world, and -- when the NPC is not loaded -- the distance to the spot
-- the game data keeps it at, with a needle on the ground pointing at
-- it. "A Squire's Test II" is the entry: its first step names Balasiel,
-- whose fixed spot in Southern San d'Oria (zone 230) the stand-in
-- player stands 45 metres north of.

-- The pin test above ticks step 1 of this quest, and the compass reads
-- the step that is still to come: the marks go first, so the target
-- points at the step that names Balasiel.
J.marks.ClearMarks('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II")

J.compass.SetTarget('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II")
check("the compass keeps its target",
  J.compass.GetTarget() ~= nil and J.compass.GetTarget().id == 'sdz_ss_squires_test_2')

-- The matching and the geometry, as pure checks on the data's own names:
-- a capital starts the name, ordinary words never match.
check("the step's NPC is found in the data's names",
  J.compass.FindName("Speak with Balasiel in Southern San d'Oria (F-7) to start the quest.")
  == 'Balasiel')
check("a name only counts with its capital",
  J.compass.FindName("speak with balasiel") == nil)
check("a step naming no known NPC gives none",
  J.compass.FindName("Defeat the bugs in the tunnel.") == nil)

check("the point of a direction",
  J.compass.PointOf(1, 0) == 'east' and J.compass.PointOf(0, 1) == 'south'
  and J.compass.PointOf(-1, 0) == 'west' and J.compass.PointOf(0, -1) == 'north'
  and J.compass.PointOf(1, 1) == 'southeast' and J.compass.PointOf(-1, -1) == 'northwest')

local known_spot = J.compass.Lookup('Balasiel', 230, { x = -138.33, z = 20.76 })
check("the lookup gives the spot in this zone",
  known_spot ~= nil and known_spot.zones == nil
  and math.abs(known_spot.distance - 45) < 0.001)
local elsewhere = J.compass.Lookup('Balasiel', 105, { x = 0, z = 0 })
check("the lookup lists the zone when the NPC is elsewhere",
  elsewhere ~= nil and elsewhere.zones ~= nil and elsewhere.zones[1] == 230)
check("the lookup knows no unknown NPC",
  J.compass.Lookup('Nobody At All', 230, { x = 0, z = 0 }) == nil)

-- The NPC is not loaded: the game data keeps its spot in this zone, so
-- the window gives the distance to it and the point of it, the spot
-- stands marked with the name, and an arrow on the ground points at it.
J.compass.Open()
check("the compass window stands", windows.journal_compass ~= nil and J.compass.IsOpen())

local npc_elem, msg_elem
for _, el in ipairs(windows.journal_compass.elements) do
  if el.id == 'c_npc' then npc_elem = el end
  if el.id == 'c_msg' then msg_elem = el end
end

check("the window gives the distance from the game data",
  npc_elem ~= nil and npc_elem.text:find('Balasiel', 1, true) ~= nil
  and npc_elem.text:find('45 meters', 1, true) ~= nil)
check("and the point of the spot", npc_elem ~= nil
  and npc_elem.text:find('to the south', 1, true) ~= nil)
check("the fixed distance says where it comes from",
  msg_elem ~= nil and msg_elem.text:find('game data') ~= nil)
check("the far distance carries no colour of its own",
  npc_elem ~= nil and npc_elem.colour == false)
check("the destination stands marked with the quest's name",
  drawn.journal_compass_ring ~= nil
  and math.abs(drawn.journal_compass_ring.spec.at.z - 65.76) < 0.001
  and math.abs(drawn.journal_compass_ring.spec.at.y - (-10.9)) < 0.001
  and drawn.journal_compass_label ~= nil
  and drawn.journal_compass_label.spec.text == "A Squire's Test II"
  and math.abs(drawn.journal_compass_label.spec.at.z - 65.76) < 0.001
  and math.abs(drawn.journal_compass_label.spec.at.y - (-13.3)) < 0.001)
-- The compass target's mark stands out in green, against the yellow the
-- overlay draws over the zone's quest givers.
check("the compass target's mark is green",
  drawn.journal_compass_ring.spec.colour[1] == 90
  and drawn.journal_compass_ring.spec.colour[2] == 235
  and drawn.journal_compass_ring.spec.colour[3] == 120)
check("the arrow points at the spot",
  drawn.journal_compass_arrow ~= nil
  and math.abs(drawn.journal_compass_arrow.spec.from.z - 21.96) < 0.001
  and math.abs(drawn.journal_compass_arrow.spec.to.z - 23.56) < 0.001
  and math.abs(drawn.journal_compass_arrow.spec.from.x - (-138.33)) < 0.001
  and math.abs(drawn.journal_compass_arrow.spec.from.y - (-11.2)) < 0.001)
check("the arrow has a head",
  drawn.journal_compass_arrow_head1 ~= nil
  and drawn.journal_compass_arrow_head2 ~= nil
  and math.abs(drawn.journal_compass_arrow_head1.spec.to.x - (-138.88)) < 0.001
  and math.abs(drawn.journal_compass_arrow_head2.spec.to.x - (-137.78)) < 0.001)

-- The NPC loads: the distance appears, the mark stands over it.
game_entities = { { name = 'Balasiel', distance = 3.2, pos = { x = 10, y = 1, z = -20 } } }
for _, f in ipairs(timers) do f() end

local npc_update = updates['journal_compass/c_npc']
check("the window gives the NPC's distance",
  npc_update ~= nil and npc_update.text:find('Balasiel', 1, true) ~= nil
  and npc_update.text:find('3.2 meters', 1, true) ~= nil)
check("the distance is coloured by how near it is",
  npc_update ~= nil and npc_update.colour ~= nil and npc_update.colour[1] == 102)
check("the window says how near it is",
  updates['journal_compass/c_msg'] ~= nil
  and updates['journal_compass/c_msg'].text:find('right here') ~= nil)
check("the ring stands at the NPC's feet",
  drawn.journal_compass_ring ~= nil
  and drawn.journal_compass_ring.spec.at.x == 10
  and math.abs(drawn.journal_compass_ring.spec.at.y - 0.9) < 0.001
  and drawn.journal_compass_ring.spec.at.z == -20)
check("the quest's name is marked over it",
  drawn.journal_compass_label ~= nil
  and drawn.journal_compass_label.spec.text == "A Squire's Test II"
  and math.abs(drawn.journal_compass_label.spec.at.y - (-1.5)) < 0.001)
check("the arrow goes with the loaded mark",
  drawn.journal_compass_arrow == nil
  and drawn.journal_compass_arrow_head1 == nil
  and drawn.journal_compass_arrow_head2 == nil)

-- The ring and the name follow the NPC as it walks, between the ticks:
-- the frame handler reads the live spot by the entity's id, as the
-- client's game.entity does.
game_entities[1].id = 77
for _, f in ipairs(timers) do f() end
game.entity = function(id)
  if id == 77 then return { id = 77, name = 'Balasiel', pos = { x = 12, y = 1, z = -18 }, distance = 2 } end
  return nil
end
ev.frame()
check("the compass's ring follows the NPC between the ticks",
  drawn.journal_compass_ring ~= nil
  and drawn.journal_compass_ring.spec.at.x == 12
  and math.abs(drawn.journal_compass_ring.spec.at.y - 0.9) < 0.001
  and drawn.journal_compass_ring.spec.at.z == -18)
check("and the quest's name follows it",
  drawn.journal_compass_label ~= nil
  and drawn.journal_compass_label.spec.at.x == 12
  and drawn.journal_compass_label.spec.at.z == -18)
check("and the name grows as the NPC comes close",
  math.abs(drawn.journal_compass_label.spec.size - 2.2) < 0.001)
game.entity = nil

-- Whole numbers past ten metres, and no colour past the last band.
game_entities = { { name = 'Balasiel', distance = 45, pos = { x = 1, y = 0, z = 2 } } }
for _, f in ipairs(timers) do f() end
check("the distance is whole past ten metres",
  updates['journal_compass/c_npc'].text:find('45 meters', 1, true) ~= nil)
check("the far distance carries no colour",
  updates['journal_compass/c_npc'].colour == false)

-- The NPC leaves: the ring over the NPC goes, the destination and the
-- arrow back to the fixed spot.
game_entities = {}
for _, f in ipairs(timers) do f() end
check("the destination stands marked again",
  drawn.journal_compass_ring ~= nil
  and math.abs(drawn.journal_compass_ring.spec.at.z - 65.76) < 0.001)
check("the arrow points at the fixed spot again",
  drawn.journal_compass_arrow ~= nil
  and drawn.journal_compass_arrow_head1 ~= nil)
check("the window gives the fixed distance again",
  updates['journal_compass/c_npc'].text:find('45 meters', 1, true) ~= nil)

-- The arrow turns with the player between the ticks: the frame handler
-- reads the live spot. Standing 30 yards west of the fixed spot, the
-- arrow points east from the player's feet.
-- (The level test's stub is pos-less and restored right after it; this
-- keeps the compass's one standing.)
game.player = function() return player_entity end
player_entity.pos = { x = -168.33, y = -10.8, z = 65.76 }
ev.frame()
check("the arrow follows the player and turns",
  drawn.journal_compass_arrow ~= nil
  and math.abs(drawn.journal_compass_arrow.spec.from.x - (-167.13)) < 0.001
  and math.abs(drawn.journal_compass_arrow.spec.from.z - 65.76) < 0.001)
check("the arrow stands in the compass's green",
  drawn.journal_compass_arrow.spec.colour[1] == 90
  and drawn.journal_compass_arrow.spec.colour[2] == 235
  and drawn.journal_compass_arrow.spec.colour[3] == 120)
player_entity.pos = { x = -138.33, y = -10.8, z = 20.76 }

-- The sheet's Compass button sets the target and opens the window.
J.compass.ClearTarget()
check("the clear target stops the compass", J.compass.GetTarget() == nil)

J.browse.OpenSheet('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II")
local actions_elem
for _, el in ipairs(windows.journal_sheet.elements) do
  if el.id == 's_actions' then actions_elem = el end
end
check("the sheet offers the compass", actions_elem ~= nil and actions_elem.items[2] == 'Compass')

uihandlers.journal_sheet('journal_sheet', { kind = 'press', id = 's_actions', index = 2 })
check("the sheet's compass button points the compass",
  J.compass.GetTarget() ~= nil and J.compass.GetTarget().id == 'sdz_ss_squires_test_2'
  and J.compass.IsOpen())
check("and shows the window", opened.journal_compass == true)

-- The window's Open button shows the entry's sheet.
J.browse.CloseSheet()
uihandlers.journal_compass('journal_compass', { kind = 'press', id = 'c_actions', index = 2 })
check("the compass opens the entry's sheet", opened.journal_sheet == true)

-- Marking a step from the sheet moves the compass along.
J.marks.ClearMarks('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II")
uihandlers.journal_sheet('journal_sheet', { kind = 'select', id = 's_list', index = 1 })
local info_lines
for _, el in ipairs(windows.journal_compass.elements) do
  if el.id == 'c_info' then info_lines = el.lines end
end
local moved_on = false
for _, l in ipairs(info_lines or {}) do
  if l.text and l.text:find('Ordelle') then moved_on = true end
end
check("the compass follows the step marked from the sheet", moved_on)

-- The window's Clear button stops the compass.
uihandlers.journal_compass('journal_compass', { kind = 'press', id = 'c_actions', index = 3 })
check("the compass's clear button stops it", J.compass.GetTarget() == nil)
check("the window goes with it", not J.compass.IsOpen())

-- /journal compass: a word in the chat without a target, the window with one.
local said_before = #said
cmds.journal('compass')
check("the command without a target says so",
  #said == said_before + 1 and said[#said]:find('sheet') ~= nil)

J.compass.SetTarget('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II")
cmds.journal('compass')
check("the command shows the window", J.compass.IsOpen())
cmds.journal('compass')
check("the command hides it again", not J.compass.IsOpen())

-- The window's own close button: the flag follows the window, the target stays.
cmds.journal('compass')
check("the window stands again", opened.journal_compass == true and J.compass.IsOpen())
uihandlers.journal_compass('journal_compass', { kind = 'close' })
check("the window's close button follows", not J.compass.IsOpen())
check("the target stays with the close", J.compass.GetTarget() ~= nil)
J.compass.ClearTarget()

-- A step that names several NPCs: the one the data keeps a spot for,
-- even when it is not the first named. The Zeruhn Report's first step
-- names the role ("any Gate Guard") and then the four guards, each in a
-- Bastok city; the role has no spot anywhere, the guards do.
local gate_names = J.compass.FindAllNames(
  "Speak with any Gate Guard: Argus (Port Bastok L-7), Cleades (Bastok Markets D-11),"
  .. " Malduc (Metalworks J-8) or Rashid (Bastok Mines H-10).")
check("the step's names come in the order they appear",
  #gate_names == 5 and gate_names[1] == 'Gate Guard' and gate_names[2] == 'Argus'
  and gate_names[3] == 'Cleades' and gate_names[4] == 'Malduc' and gate_names[5] == 'Rashid')
check("an ordinary step names what it has",
  #J.compass.FindAllNames("Speak with Balasiel in Southern San d'Oria (F-7).") == 1)
check("a step naming no NPC gives none", #J.compass.FindAllNames("Defeat the bugs.") == 0)

-- In Bastok Mines (zone 234) the guard with a spot is Rashid: the
-- compass points at him from the game data, not only when he loads.
game.zone = function() return 234 end
res_zone_names[234] = 'Bastok Mines'
player_entity.pos = { x = 0, y = 0, z = 0 }
J.marks.ClearMarks('mission', 'bastok', '0', 'The Zeruhn Report')
J.compass.SetTarget('mission', 'bastok', '0', 'The Zeruhn Report')
J.compass.Open()
for _, f in ipairs(timers) do f() end

local gate_npc = updates['journal_compass/c_npc']
check("the named guard with a spot is pointed at",
  gate_npc ~= nil and gate_npc.text:find('Rashid', 1, true) ~= nil)
check("with his distance from the game data",
  gate_npc ~= nil and gate_npc.text:find('124 meters', 1, true) ~= nil)
check("the destination marks his spot with the mission's name",
  drawn.journal_compass_ring ~= nil
  and math.abs(drawn.journal_compass_ring.spec.at.x - (-8.44)) < 0.001
  and math.abs(drawn.journal_compass_ring.spec.at.z - (-123.58)) < 0.001
  and drawn.journal_compass_label ~= nil
  and drawn.journal_compass_label.spec.text == 'The Zeruhn Report')
check("the arrow stands", drawn.journal_compass_arrow ~= nil
  and drawn.journal_compass_arrow_head1 ~= nil)

-- The zone goes back as it was, and the target with the test.
J.compass.ClearTarget()
game.zone = function() return 230 end
res_zone_names[234] = nil
player_entity.pos = { x = -138.33, y = -10.8, z = 20.76 }

-- The quest-NPC overlay: the givers of the quests still to come, in the
-- world in yellow, behind the journal window's toggle. The packet sets a
-- known state -- bit 0 (Glenne) under way, the rest of San d'Oria to
-- come -- and Rosel stays completed from above.
feed(0x0050, string.char(0x01) .. string.rep(string.char(0), 31))
check("the overlay test sets its quest states",
  tracker.GetQuestStatus('sandoria', 0) == 'active'
  and tracker.GetQuestStatus('sandoria', 5) == 'not_started'
  and tracker.GetQuestStatus('sandoria', 2) == 'completed')

-- Three givers stand loaded: Hanaa Punaa (to come), Glenne (under way),
-- Rosel (done). Only the first gets a mark.
game_entities = {
  { name = 'Hanaa Punaa', distance = 5, pos = { x = -130, y = 0, z = 20 } },
  { name = 'Glenne', distance = 6, pos = { x = -140, y = 0, z = 25 } },
  { name = 'Rosel', distance = 7, pos = { x = -145, y = 0, z = 30 } },
}

check("the overlay starts off", J.compass.QuestMarksEnabled() == false)

uihandlers.journal('journal', { kind = 'press', id = 'toggles', index = 3 })
check("the journal's toggle turns the overlay on", J.compass.QuestMarksEnabled() == true)

check("the giver of a quest to come is marked",
  drawn['journal_qmark_ring_hanaa_punaa'] ~= nil
  and drawn['journal_qmark_label_hanaa_punaa'] ~= nil)
check("the giver of a quest under way is not marked",
  drawn['journal_qmark_ring_glenne'] == nil)
check("the giver of a finished quest is not marked",
  drawn['journal_qmark_ring_rosel'] == nil)

-- The mark is the compass's, in yellow: a ring at the feet and the
-- giver's quest over it, at the spot the game has her loaded at.
local hanaa_ring = drawn['journal_qmark_ring_hanaa_punaa']
local hanaa_label = drawn['journal_qmark_label_hanaa_punaa']
check("the mark is a yellow ring",
  hanaa_ring ~= nil and hanaa_ring.spec.radius == 1.5
  and hanaa_ring.spec.colour[1] == 255 and hanaa_ring.spec.colour[2] == 220
  and hanaa_ring.spec.colour[3] == 40)
check("the ring stands at the giver's feet",
  hanaa_ring ~= nil and hanaa_ring.spec.at.x == -130
  and hanaa_ring.spec.at.z == 20 and hanaa_ring.spec.at.y == -0.1)
check("the giver is marked with her quest",
  hanaa_label ~= nil and hanaa_label.spec.text == 'The Seamstress'
  and hanaa_label.spec.at.y == -2.5)

-- The overlay's ring follows the giver as she walks, between the ticks,
-- by the entity id the tick recorded.
game_entities[1].id = 4242
for _, f in ipairs(timers) do f() end
game.entity = function(id)
  if id == 4242 then return { id = 4242, name = 'Hanaa Punaa', pos = { x = -125, y = 0, z = 24 }, distance = 2 } end
  return nil
end
ev.frame()
check("the overlay's ring follows the giver between the ticks",
  drawn['journal_qmark_ring_hanaa_punaa'] ~= nil
  and drawn['journal_qmark_ring_hanaa_punaa'].spec.at.x == -125
  and drawn['journal_qmark_ring_hanaa_punaa'].spec.at.z == 24)
check("and her quest name follows it",
  drawn['journal_qmark_label_hanaa_punaa'] ~= nil
  and drawn['journal_qmark_label_hanaa_punaa'].spec.at.x == -125)
check("and the name grows as the giver comes close",
  math.abs(drawn['journal_qmark_label_hanaa_punaa'].spec.size - 2.2) < 0.001)
game.entity = nil

-- With the game not holding her loaded, the mark stands at the spot the
-- data keeps her at: Southern San d'Oria, -179.73 / 27.57.
game_entities = {}
for _, f in ipairs(timers) do f() end
check("an unloaded giver is marked at her data spot",
  drawn['journal_qmark_ring_hanaa_punaa'] ~= nil
  and math.abs(drawn['journal_qmark_ring_hanaa_punaa'].spec.at.x - (-179.73)) < 0.001
  and math.abs(drawn['journal_qmark_ring_hanaa_punaa'].spec.at.z - 27.57) < 0.001)

-- The toggle turns it off, and the marks go with it.
uihandlers.journal('journal', { kind = 'press', id = 'toggles', index = 3 })
check("the journal's toggle turns the overlay off", J.compass.QuestMarksEnabled() == false)
check("the marks go with the toggle",
  drawn['journal_qmark_ring_hanaa_punaa'] == nil
  and drawn['journal_qmark_label_hanaa_punaa'] == nil)

-- The half-second tick keeps the overlay current: Hanaa Punaa gives
-- three quests to come (tracker_ids 5, 15 and 31); when the last is
-- done, her mark goes on the next pass. The packet sets bits 5, 15 and
-- 31 of the San d'Oria completed log.
uihandlers.journal('journal', { kind = 'press', id = 'toggles', index = 3 })
feed(0x0090, string.char(0x20, 0x80, 0x00, 0x80) .. string.rep(string.char(0), 28))
check("all three of her quests are done",
  tracker.GetQuestStatus('sandoria', 5) == 'completed'
  and tracker.GetQuestStatus('sandoria', 15) == 'completed'
  and tracker.GetQuestStatus('sandoria', 31) == 'completed')
for _, f in ipairs(timers) do f() end
check("a giver with nothing left to give loses her mark on the tick",
  drawn['journal_qmark_ring_hanaa_punaa'] == nil)

-- The //journal questmarks command toggles the overlay too, and says so.
said = {}
cmds.journal('questmarks')
check("the command turns the overlay off", J.compass.QuestMarksEnabled() == false)
check("the command says so", said[#said] and said[#said]:find('quest marks off', 1, true))
said = {}
cmds.journal('questmarks')
check("the command turns it back on", J.compass.QuestMarksEnabled() == true)
check("the command says so again", said[#said] and said[#said]:find('quest marks on', 1, true))

-- The overlay offers the quest the player can actually take, not merely
-- the first not yet started. Nbu Latteh gives two: "Mom, the Adventurer?"
-- (no prerequisite) and "The Signpost Marks the Spot" (prerequisite: Mom,
-- the Adventurer?). Until the first is done the giver has only the first
-- to hand over; once it is, the second takes its place. Bastok's logs are
-- current 0x0058 and completed 0x0098; bit 21 of the completed log is Mom.
feed(0x0058, string.rep(string.char(0), 32))
feed(0x0098, string.rep(string.char(0), 32))
game_entities = {
  { name = 'Nbu Latteh', distance = 5, pos = { x = 12, y = 0, z = -18 } },
}
for _, f in ipairs(timers) do f() end
check("the mark shows the quest that can be taken now",
  drawn['journal_qmark_label_nbu_latteh'] ~= nil
  and drawn['journal_qmark_label_nbu_latteh'].spec.text == 'Mom, the Adventurer?')

-- Finishing "Mom, the Adventurer?" unlocks "The Signpost Marks the Spot";
-- the mark follows on the next pass.
feed(0x0098, string.char(0x00, 0x00, 0x20) .. string.rep(string.char(0), 29))
check("the prerequisite is completed",
  tracker.GetQuestStatus('bastok', 21) == 'completed')
for _, f in ipairs(timers) do f() end
check("the mark follows to the quest the prerequisite unlocks",
  drawn['journal_qmark_label_nbu_latteh'] ~= nil
  and drawn['journal_qmark_label_nbu_latteh'].spec.text == 'The Signpost Marks the Spot')

-- The compass window's Done button and the //journal done command tick
-- off the step the target waits for, as the tracker window's Done does.
-- "A Squire's Test II" waits for six steps, Balasiel to Ordelle's Caves.
J.marks.ClearMarks('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II")
J.compass.SetTarget('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II")
J.compass.Open()

local compass_actions
for _, el in ipairs(windows.journal_compass.elements) do
  if el.id == 'c_actions' then compass_actions = el end
end

check("the compass window offers Done first",
  compass_actions ~= nil
  and compass_actions.items[1] == 'Done'
  and compass_actions.items[2] == 'Open'
  and compass_actions.items[3] == 'Clear')

-- The step the window waits for, as the text of its lines.
local function compass_step_text()
  for _, el in ipairs(windows.journal_compass.elements) do
    if el.id == 'c_info' then
      local parts = {}
      for _, line in ipairs(el.lines or {}) do
        parts[#parts + 1] = line.text or ''
      end
      return table.concat(parts, ' ')
    end
  end
  return ''
end

check("the window waits for the first step",
  compass_step_text():find('Balasiel', 1, true) ~= nil)

uihandlers.journal_compass('journal_compass', { kind = 'press', id = 'c_actions', index = 1 })
check("the Done button ticks the step off",
  J.marks.IsMarked('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II", 1))
check("and the window moves to the step after it",
  compass_step_text():find("Ordelle", 1, true) ~= nil)

-- The command does the same, and says which step of which entry.
said = {}
cmds.journal('done')
check("the command ticks the next step off",
  J.marks.IsMarked('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II", 2))
check("the command says which step of which entry",
  said[#said] ~= nil
  and said[#said]:find('step 2', 1, true) ~= nil
  and said[#said]:find("A Squire's Test II", 1, true) ~= nil)

-- Without a target the command says so, as //journal compass does.
J.compass.ClearTarget()
said = {}
cmds.journal('done')
check("the command without a target says so",
  said[#said] ~= nil and said[#said]:find('set the compass', 1, true) ~= nil)

-- With every step ticked there is nothing left to tick off.
J.compass.SetTarget('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II")
local squire_steps
for _, quest in ipairs(tracker.GetQuestArea('sandoria')) do
  if quest.id == 'sdz_ss_squires_test_2' then
    squire_steps = J.entries.Steps(quest)
  end
end
J.marks.ClearMarks('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II")
for index = 1, #(squire_steps or {}) do
  J.marks.ToggleMark('quest', 'sandoria', 'sdz_ss_squires_test_2', "A Squire's Test II", index)
end
said = {}
cmds.journal('done')
check("the command says when nothing is left to tick",
  said[#said] ~= nil and said[#said]:find('all its steps ticked', 1, true) ~= nil)
J.compass.ClearTarget()

io.write(string.format("%d passed, %d failed\n", passed, failed))
os.exit(failed == 0 and 0 or 1)
