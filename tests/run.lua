-- Runs ForeverLogbook.lua against a small fake WoW API and plays through a
-- session: login, /played, XP and gold, a dungeon, a death, a level-up and
-- logout. Then a second login on the same character. Fails loudly on any
-- wrong value. Run from the repo root with Lua 5.1 (WoW's version):
--   lua5.1 tests/run.lua

local clock = 1800000000
local state = {
  -- WoW Forever: a surname where the realm would be, and no realm (#3).
  name = "Tricorius", surname = "Moonblade", realm = "", class = "WARRIOR", race = "Dwarf", faction = "Alliance",
  level = 14, xp = 1200, xpMax = 7400, rested = 900, money = 12345, resting = false,
  zone = "Elwynn Forest", subzone = "Goldshire", inside = false, instance = nil,
  map = 1429, pos = { 0.4213, 0.6577 }, -- x, y from 0 to 1; nil where the game gives none
}
local frames, timers, chat, playedRequests = {}, {}, {}, 0

function time() return clock end
function date(fmt, t) return os.date(fmt, t) end
function strlower(s) return string.lower(s) end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
-- Frames and font strings: the calls the addon uses are recorded, and any
-- other widget call (SetPoint, SetWidth, ...) is a no-op.
local noop = function() end
local widget = { __index = function() return noop end }
local fontstrings, checkbuttons = {}, {}
local function fontString()
  local fs = setmetatable({}, widget)
  function fs:SetText(t) self.text = t end
  fontstrings[#fontstrings + 1] = fs
  return fs
end
function CreateFrame(kind, _, _, template)
  local f = setmetatable({ events = {}, scripts = {}, template = template }, widget)
  function f:SetScript(name, fn) self.scripts[name] = fn; if name == "OnEvent" then self.handler = fn end end
  function f:CreateFontString() return fontString() end
  function f:SetChecked(v) self.checked = v and true or false end
  function f:GetChecked() return self.checked end
  function f:CreateTexture() return setmetatable({}, widget) end
  function f:SetMinMaxValues(lo, hi) self.min, self.max = lo, hi end
  function f:SetValue(v) self.value = v end
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  if kind == "CheckButton" then checkbuttons[#checkbuttons + 1] = f end
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:IsEventRegistered(e) return self.events[e] == true end
  frames[#frames + 1] = f
  return f
end
local tickers = {}
C_Timer = {
  After = function(_, fn) timers[#timers + 1] = fn end,
  NewTicker = function(_, fn) tickers[#tickers + 1] = fn; return {} end,
}
local function tick()
  for _, fn in ipairs(tickers) do fn() end
end
-- WoW's Settings panel: records the one category and whether it was opened.
local settingsPanel, settingsOpened
Settings = {
  RegisterCanvasLayoutCategory = function(frame, name)
    settingsPanel = frame
    return { name = name, GetID = function() return 42 end }
  end,
  RegisterAddOnCategory = noop,
  OpenToCategory = function(id) settingsOpened = id end,
}
local centre = {}
UIErrorsFrame = { AddMessage = function(_, msg) centre[#centre + 1] = msg end }
C_AddOns = { GetAddOnMetadata = function(_, key) return key == "Version" and "1.0.0" or nil end }
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) chat[#chat + 1] = msg end }
SlashCmdList = {}
function UnitFullName() return state.name, state.surname end
function GetRealmName() return state.realm end
function UnitClass() return "Warrior", state.class end
function UnitRace() return state.race, state.race end
function UnitFactionGroup() return state.faction end
function UnitLevel() return state.level end
function UnitXP() return state.xp end
function UnitXPMax() return state.xpMax end
function GetXPExhaustion() return state.rested end
function IsResting() return state.resting end
function GetMoney() return state.money end
function GetRealZoneText() return state.zone end
function GetSubZoneText() return state.subzone end
-- C_Map hands back a Vector2D; the real one has GetXY.
C_Map = {
  GetBestMapForUnit = function() return state.map end,
  GetPlayerMapPosition = function()
    local p = state.pos
    return p and { x = p[1], y = p[2], GetXY = function(self) return self.x, self.y end } or nil
  end,
}
function IsInInstance() return state.inside, state.inside and "party" or "none" end
function GetInstanceInfo() return state.instance, "party", 1, "Normal", 5, 0, false, 9001 end
function GetNumGroupMembers() return 2 end
function RequestTimePlayed() playedRequests = playedRequests + 1 end
-- Two chat windows that print /played when they hear TIME_PLAYED_MSG, and
-- another addon that also listens for it.
local printedPlayed, otherAddonHeard = 0, 0
NUM_CHAT_WINDOWS = 10
for i = 1, 2 do
  local f = CreateFrame("Frame")
  f:SetScript("OnEvent", function() printedPlayed = printedPlayed + 1 end)
  f:RegisterEvent("TIME_PLAYED_MSG")
  _G["ChatFrame" .. i] = f
end
local other = CreateFrame("Frame")
other:SetScript("OnEvent", function() otherAddonHeard = otherAddonHeard + 1 end)
other:RegisterEvent("TIME_PLAYED_MSG")

local function fire(event, ...)
  local listening = {}
  for _, f in ipairs(frames) do
    if f.events[event] then listening[#listening + 1] = f end
  end
  for _, f in ipairs(listening) do f.handler(f, event, ...) end
end
local function runTimers()
  local t = timers; timers = {}
  for _, fn in ipairs(t) do fn() end
end
local function playedReply(total, level)
  fire("TIME_PLAYED_MSG", total, level)
end
local failures = 0
local function check(label, got, want)
  if got ~= want then
    failures = failures + 1
    print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
  else
    print("ok   " .. label)
  end
end

-- Load the addon the way the client does: the file gets (name, namespace).
local chunk = assert(loadfile("ForeverLogbook/ForeverLogbook.lua"))
chunk("ForeverLogbook", {})

-- A saved file from schema 1, which keyed records "Name-Surname" and saved
-- the surname as the realm.
ForeverLogbookDB = { schema = 1, characters = {
  ["Mauldrin-Snuggleclaw"] = { name = "Mauldrin", realm = "Snuggleclaw", class = "DRUID",
    sessions = { { login = 1, logout = 2 } }, levels = {}, dungeons = {}, deaths = {}, played = {} },
} }

-- First login.
fire("ADDON_LOADED", "ForeverLogbook")
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD")
-- WoW Forever prints /played at every login on its own (#7).
playedReply(36000, 1800)
runTimers()
check("the game's login /played is used, nothing asked", playedRequests, 0)
check("the login /played prints as usual", printedPlayed, 2)
check("other addons hear it", otherAddonHeard, 1)
check("chat windows never unregistered", ChatFrame1:IsEventRegistered("TIME_PLAYED_MSG"), true)

local c = ForeverLogbookDB.characters["Tricorius Moonblade"]
check("keyed by name and surname", c ~= nil, true)
check("schema", ForeverLogbookDB.schema, 2)
check("surname", c.surname, "Moonblade")
check("no realm saved when the game has none", c.realm, nil)
local m = ForeverLogbookDB.characters["Mauldrin Snuggleclaw"]
check("schema 1 record moved to the new key", m ~= nil, true)
check("old key gone", ForeverLogbookDB.characters["Mauldrin-Snuggleclaw"], nil)
check("migrated surname", m and m.surname, "Snuggleclaw")
check("migrated realm cleared", m and m.realm, nil)
check("migrated history kept", m and #m.sessions, 1)
check("class", c.class, "WARRIOR")
check("played total", c.played.total, 36000)
check("session played_start", c.sessions[1].played_start, 36000)

clock = clock + 600
state.xp, state.money = 3000, 15000
fire("PLAYER_XP_UPDATE"); fire("PLAYER_MONEY")
check("xp tracked", c.xp.current, 3000)
check("money tracked", c.money, 15000)
check("not resting in the open", c.xp.resting, false)
check("xp read time", c.xp.at, clock)

-- Into an inn: resting is saved with the time (#9).
state.resting = true
fire("PLAYER_UPDATE_RESTING")
check("resting in an inn", c.xp.resting, true)
check("resting read time", c.xp.at, clock)
-- The alert waits 2 seconds; resting held, so it's announced (#13).
runTimers()
check("resting announced mid-screen", centre[#centre], "Resting: log out here for full-rate rested XP")
check("and in chat", chat[#chat]:find("full-rate rested XP", 1, true) ~= nil, true)
-- Out and straight back in (a town's edge): nothing new is said.
local said = #centre
state.resting = false
fire("PLAYER_UPDATE_RESTING")
state.resting = true
fire("PLAYER_UPDATE_RESTING")
runTimers()
check("a flicker at the town's edge stays quiet", #centre, said)
state.resting = false
fire("PLAYER_UPDATE_RESTING")
runTimers()
check("leaving announced", centre[#centre], "No longer resting")

-- A dungeon run with a death inside.
state.inside, state.instance, state.zone, state.subzone, state.pos = true, "Hall of Thanes", "Hall of Thanes", "", nil
fire("ZONE_CHANGED_NEW_AREA")
fire("ZONE_CHANGED_NEW_AREA") -- moving between areas inside doesn't open a second row
check("one dungeon row", #c.dungeons, 1)
check("dungeon name", c.dungeons[1].name, "Hall of Thanes")
clock = clock + 300
fire("PLAYER_DEAD")
check("death logged in the dungeon", c.deaths[1].dungeon, "Hall of Thanes")
clock = clock + 1500
state.level = 15
fire("PLAYER_LEVEL_UP", 15)
check("level-up logged", c.levels[1].level, 15)
check("level-up zone", c.levels[1].zone, "Hall of Thanes")
runTimers()
check("nothing asked at a level-up", playedRequests, 0)
check("level-up gets the estimated /played", c.levels[1].played, 38400)
check("nothing printed at a level-up", printedPlayed, 2)
clock = clock + 600
state.inside, state.instance, state.zone, state.subzone = false, nil, "Dun Morogh", "Kharanos"
state.map, state.pos = 1426, { 0.4567, 0.5123 }
fire("ZONE_CHANGED_NEW_AREA")
check("dungeon closed on leaving", c.dungeons[1].left, clock)
check("dungeon level at the end", c.dungeons[1].level_end, 15)

-- Slash command output.
SlashCmdList.FOREVERLOGBOOK("")
check("summary printed", #chat >= 4, true)
local saysResting = false
for _, m in ipairs(chat) do if m:find("Not resting (", 1, true) then saysResting = true end end
check("/flog says whether you're resting", saysResting, true)
SlashCmdList.FOREVERLOGBOOK("dungeons")
check("dungeon list mentions the run", chat[#chat]:find("Hall of Thanes", 1, true) ~= nil, true)

-- /flog played asks the server; the answer prints, since the player asked.
SlashCmdList.FOREVERLOGBOOK("played")
check("/flog played asks", playedRequests, 1)

-- Logout. By PLAYER_LOGOUT the real client answers 0 for gold and XP
-- (issue #1), so the fake does too.
clock = clock + 60
state.xp, state.xpMax, state.rested, state.money = 0, 0, 0, 0
fire("PLAYER_LOGOUT")
local s = c.sessions[1]
check("session logout", s.logout, clock)
check("session level_end", s.level_end, 15)
check("session played_end", s.played_end, 38400 + 660)
check("session zone", s.zone, "Dun Morogh")
check("session subzone", s.subzone, "Kharanos")
check("session map", s.map, 1426)
check("session x, as a percentage", s.x, 45.7)
check("session y, as a percentage", s.y, 51.2)
check("gold kept at logout", s.money_end, 15000)
check("character gold kept at logout", c.money, 15000)
check("XP kept at logout", c.xp.current, 3000)
check("XP max kept at logout", c.xp.max, 7400)

-- Second login on the same character keeps history.
clock = clock + 3600
fire("PLAYER_LOGIN")
check("second session row", #c.sessions, 2)
-- No login /played from the game this time: the addon asks after 15 s.
runTimers()
check("asks when the game's login /played doesn't come", playedRequests, 2)
check("history kept", #c.levels, 1)

-- Logout in open country: no subzone, still a position (#31).
state.subzone, state.pos = "", { 0.3, 0.75 }
fire("ZONE_CHANGED")
fire("PLAYER_LOGOUT")
s = c.sessions[2]
check("open country: subzone empty", s.subzone, "")
check("open country: x", s.x, 30)
check("open country: y", s.y, 75)

-- Logout in a dungeon: the game gives no position there.
fire("PLAYER_LOGIN")
state.inside, state.instance, state.zone, state.pos = true, "Hall of Thanes", "Hall of Thanes", nil
fire("ZONE_CHANGED_NEW_AREA")
fire("PLAYER_LOGOUT")
s = c.sessions[3]
check("dungeon logout: zone", s.zone, "Hall of Thanes")
check("dungeon logout: no map", s.map, nil)
check("dungeon logout: no x", s.x, nil)
check("dungeon logout: no y", s.y, nil)

-- What the real client does (found in game): at logout it still names the
-- zone but gives no position. The ticker's last reading is used.
fire("PLAYER_LOGIN")
check("one location ticker however many logins", #tickers, 1)
state.inside, state.instance, state.zone, state.subzone = false, nil, "Stormwind City", "Trade District"
state.map, state.pos = 1453, { 0.6, 0.7 }
fire("ZONE_CHANGED_NEW_AREA")
state.pos = { 0.6234, 0.7151 } -- walked a little, no zone event
tick()
state.map, state.pos = nil, nil
fire("PLAYER_LOGOUT")
s = c.sessions[4]
check("no position at logout: zone read live", s.subzone, "Trade District")
check("no position at logout: last map", s.map, 1453)
check("no position at logout: ticker's x", s.x, 62.3)
check("no position at logout: ticker's y", s.y, 71.5)

-- A client that has gone blank by logout, like gold and XP in #1: the
-- last place read during play is saved instead.
fire("PLAYER_LOGIN")
state.inside, state.instance, state.zone, state.subzone = false, nil, "Dun Morogh", "Kharanos"
state.map, state.pos = 1426, { 0.47, 0.52 }
fire("ZONE_CHANGED_NEW_AREA")
state.zone, state.subzone, state.map, state.pos = "", "", nil, nil
fire("PLAYER_LOGOUT")
s = c.sessions[5]
check("blank at logout: last zone kept", s.zone, "Dun Morogh")
check("blank at logout: last subzone kept", s.subzone, "Kharanos")
check("blank at logout: last map kept", s.map, 1426)
check("blank at logout: last x kept", s.x, 47)
state.zone, state.subzone, state.map, state.pos = "Dun Morogh", "Kharanos", 1426, { 0.47, 0.52 }

-- A realm, if the game ever gives one, joins the key.
state.realm = "Elune"
fire("PLAYER_LOGIN")
local r = ForeverLogbookDB.characters["Tricorius Moonblade-Elune"]
check("realm in the key when there is one", r and r.realm, "Elune")
c = r

-- Options panel and login line (#11).
check("panel registered with Settings", settingsPanel ~= nil, true)
check("panel name", settingsPanel and settingsPanel.name, "Forever Logbook")
local loginLines = 0
for _, m in ipairs(chat) do if m:find("logging Tricorius Moonblade", 1, true) then loginLines = loginLines + 1 end end
check("login line said at each login", loginLines, 2)
state.xp, state.xpMax, state.rested = 3000, 7400, 900
fire("PLAYER_XP_UPDATE")
RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43, colorStr = "ffc79c6e" } }
SlashCmdList.FOREVERLOGBOOK("options")
check("/flog options opens the panel", settingsOpened, 42)
local text = {}
for _, fs in ipairs(fontstrings) do text[#text + 1] = rawget(fs, "text") or "" end
text = table.concat(text, "\n")
check("panel shows the status", text:find("Logging Tricorius Moonblade · 3 characters", 1, true) ~= nil, true)
check("panel shows the version", text:find("Version 1.0.0", 1, true) ~= nil, true)
check("panel shows the last 7 days", text:find("Last 7 days", 1, true) ~= nil, true)
local listed = false
for _, row in ipairs(settingsPanel.report.rows) do
  if row.name:find("Mauldrin Snuggleclaw", 1, true) and row.level == "Level 0" then listed = true end
end
check("panel lists other characters", listed, true)
check("the character on is first, playing now", settingsPanel.report.rows[1].seen:find("playing now", 1, true) ~= nil, true)
check("names in class colours", settingsPanel.report.name:find("|cffc79c6e", 1, true) == 1, true)
check("panel shows the two stat columns", text:find("Played|r", 1, true) ~= nil and text:find("All time|r", 1, true) ~= nil, true)
check("XP bar text", settingsPanel.report.xpText, "3,000 / 7,400 XP · 900 rested (12% of a level)")
check("XP bar fill", rawget(settingsPanel.xp.bar, "value"), 3000)
check("rested band past the XP", rawget(settingsPanel.xp, "value"), 3900)
local greet = checkbuttons[1]
check("login line box starts ticked", greet and greet:GetChecked(), true)
greet:SetChecked(false)
greet.scripts.OnClick(greet)
check("unticking saves the setting", ForeverLogbookDB.options.login_line, false)
local restBox = checkbuttons[2]
check("resting alerts box starts ticked", restBox and restBox:GetChecked(), true)
check("panel says whether you're resting", text:find("Not resting|r: log out in an inn", 1, true) ~= nil, true)
restBox:SetChecked(false)
restBox.scripts.OnClick(restBox)
check("resting alerts setting saved", ForeverLogbookDB.options.resting_alerts, false)
local quietCentre = #centre
state.resting = true
fire("PLAYER_UPDATE_RESTING")
runTimers()
check("no resting alert once turned off", #centre, quietCentre)
state.resting = false
local before = #chat
fire("PLAYER_LOGIN")
runTimers()
local quiet = true
for i = before + 1, #chat do if chat[i]:find("logging ", 1, true) then quiet = false end end
check("no login line once turned off", quiet, true)
c = ForeverLogbookDB.characters["Tricorius Moonblade-Elune"]

-- Lists stay capped.
for _ = 1, 510 do fire("PLAYER_DEAD") end
check("deaths capped at 500", #c.deaths, 500)

print(failures == 0 and "all passed" or (failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
