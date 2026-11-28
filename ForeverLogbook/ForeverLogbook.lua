-- Forever Logbook: a quiet logbook for every character in WoW Forever.
--
-- It records, per character, into the ForeverLogbookDB saved variable:
--   played    /played totals (all time and this level), from the game's
--             own /played at login, estimated from the clock in between
--   sessions  one row per login: start and end time, level, played time
--             and gold at each end, and the zone you logged out in
--   levels    one row per level-up: when, where, and /played at that moment
--   dungeons  one row per instance visit: name, difficulty, level, in and out
--   deaths    one row per death: when, where, and at what level
--   xp, money the latest XP, rested XP and gold
--
-- Nothing leaves your machine. WoW writes the file on logout or /reload
-- (WTF/Account/<account>/SavedVariables/ForeverLogbook.lua), and desktop
-- tools can read it from there. The format is described in the README and
-- carries a `schema` number that only changes when a reader would break.
--
-- /flog shows this character's summary; /flog options opens the panel
-- (Options > AddOns > Forever Logbook) with stats for this character and
-- the rest; /flog help lists the rest.

local SCHEMA = 2
local KEEP = 500 -- rows kept per list; the oldest go first
local WEEK = 7 * 86400
local ADDON = ...

local frame = CreateFrame("Frame")
local char -- this character's record
local session -- the open session row
local dungeon -- the open dungeon row, if inside an instance

local function now()
  return time()
end

local function push(list, row)
  list[#list + 1] = row
  while #list > KEEP do
    table.remove(list, 1)
  end
end

local function say(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff9fd3ffForever Logbook|r: " .. msg)
end

local function zone()
  local z = GetRealZoneText and GetRealZoneText() or ""
  return (z and z ~= "") and z or (GetZoneText and GetZoneText() or "")
end

-- The addon never touches chat (issue #7). WoW Forever prints /played at
-- every login and the addon reads that reply (TIME_PLAYED_MSG); it asks
-- the server itself only when no reply has come 15 seconds after login,
-- or when the player types /flog played. Either way the answer prints.
local function requestPlayed()
  RequestTimePlayed()
end
-- Played time right now: the last /played answer plus the time since.
local function playedNow()
  local p = char and char.played
  if not p or not p.total then
    return nil
  end
  return p.total + math.max(0, now() - (p.at or now()))
end

-- Read level, gold and XP from the game. Never called at logout: by then
-- the client answers 0 for gold and XP (issue #1), so logout uses the last
-- values read during play.
local function snapshot()
  char.level = UnitLevel("player")
  char.money = GetMoney()
  local max = UnitXPMax("player")
  if max and max > 0 then -- 0 means the client isn't ready to say
    char.xp = {
      current = UnitXP("player"),
      max = max,
      rested = GetXPExhaustion() or 0,
      -- In an inn or capital: rested XP grows about 4x faster offline (#9).
      resting = IsResting() and true or false,
      at = now(),
    }
  end
  char.updated = now()
end

-- WoW Forever characters have surnames and no realm: UnitFullName gives
-- (name, surname) and GetRealmName gives "" (issue #3). A record is keyed
-- "Name Surname", with "-Realm" added if a realm ever shows up.
local function blank(value)
  return value == nil or value == ""
end

local function characterKey(name, surname, realm)
  local key = blank(surname) and name or (name .. " " .. surname)
  return blank(realm) and key or (key .. "-" .. realm)
end

-- Schema 1 keyed records "Name-Surname" and saved the surname as `realm`.
local function migrate(db)
  if (db.schema or 1) >= 2 then
    return
  end
  local moved = {}
  for key, c in pairs(db.characters or {}) do
    if c.name and not blank(c.realm) and key == c.name .. "-" .. c.realm then
      c.surname, c.realm = c.realm, nil
      moved[characterKey(c.name, c.surname, nil)] = c
    else
      moved[key] = c
    end
  end
  db.characters = moved
end

local function setupCharacter()
  ForeverLogbookDB = ForeverLogbookDB or {}
  local db = ForeverLogbookDB
  db.characters = db.characters or {}
  -- Account-wide settings (#11). login_line: nil or true = on.
  db.options = db.options or {}
  migrate(db)
  db.schema = SCHEMA

  local name, surname = UnitFullName("player")
  local realm = GetRealmName and GetRealmName() or nil
  if blank(realm) or realm == surname then
    realm = nil
  end
  local key = characterKey(name, surname, realm)
  local _, class = UnitClass("player")
  local _, race = UnitRace("player")
  local faction = UnitFactionGroup("player")

  char = db.characters[key] or {}
  db.characters[key] = char
  char.name, char.surname, char.realm = name, (not blank(surname)) and surname or nil, realm
  char.class, char.race, char.faction = class, race, faction
  char.played = char.played or {}
  char.sessions = char.sessions or {}
  char.levels = char.levels or {}
  char.dungeons = char.dungeons or {}
  char.deaths = char.deaths or {}
  snapshot()
end

local function startSession()
  session = {
    login = now(),
    level_start = char.level,
    money_start = char.money,
    played_start = nil, -- filled by the first /played answer
  }
  push(char.sessions, session)
end

local function closeDungeon()
  if dungeon then
    dungeon.left = now()
    dungeon.level_end = UnitLevel("player")
    dungeon = nil
  end
end

-- Called on every zone change: open a dungeon row when we enter a party or
-- raid instance, close it when we leave (or switch to another one).
local function checkInstance()
  local inside, kind = IsInInstance()
  if inside and (kind == "party" or kind == "raid") then
    local name, _, difficultyID, difficultyName, _, _, _, instanceID = GetInstanceInfo()
    if dungeon and dungeon.instance_id == instanceID then
      return
    end
    closeDungeon()
    dungeon = {
      name = name,
      instance_id = instanceID,
      kind = kind,
      difficulty = difficultyName ~= "" and difficultyName or nil,
      difficulty_id = difficultyID,
      entered = now(),
      level = UnitLevel("player"),
      group = GetNumGroupMembers and GetNumGroupMembers() or nil,
    }
    push(char.dungeons, dungeon)
  else
    closeDungeon()
  end
end

local function closeSession()
  if not session then
    return
  end
  char.updated = now()
  session.logout = now()
  session.level_end = char.level
  session.money_end = char.money
  session.played_end = playedNow()
  session.zone = zone()
  closeDungeon()
end

local function duration(seconds)
  seconds = math.floor(seconds or 0)
  local d, h, m = math.floor(seconds / 86400), math.floor(seconds % 86400 / 3600), math.floor(seconds % 3600 / 60)
  if d > 0 then
    return string.format("%dd %dh %dm", d, h, m)
  elseif h > 0 then
    return string.format("%dh %dm", h, m)
  end
  return string.format("%dm", m)
end

local function summary()
  local played = playedNow()
  say(string.format("%s, level %d %s", char.surname and (char.name .. " " .. char.surname) or char.name,
    char.level or 0, char.class or ""))
  if played then
    say("Played " .. duration(played) .. ", this level " .. duration((char.played.level or 0) + (played - char.played.total)))
  else
    say("Played time not known yet (try /flog played)")
  end
  if session then
    say("This session " .. duration(now() - session.login))
  end
  -- Resting right now, and how much rested XP is banked (#13).
  local rested = char.xp and char.xp.max and char.xp.max > 0
    and string.format(" (%d%% of a level banked)", math.floor(100 * (char.xp.rested or 0) / char.xp.max + 0.5)) or ""
  say((IsResting() and "Resting now: log out here for full-rate rested XP" or "Not resting") .. rested)
  local last = char.levels[#char.levels]
  if last then
    say(string.format("Last level-up: %d, %s, in %s", last.level, date("%Y-%m-%d %H:%M", last.at), last.zone or "?"))
  end
  say(string.format("%d sessions, %d level-ups, %d dungeon visits, %d deaths logged",
    #char.sessions, #char.levels, #char.dungeons, #char.deaths))
end

-- Stats for the options panel and the login line (#11) ----------------------

local function fullName(c)
  return c.surname and (c.name .. " " .. c.surname) or (c.name or "?")
end

local function coins(copper)
  copper = math.floor(math.abs(copper or 0))
  if GetCoinTextureString then
    return GetCoinTextureString(copper)
  end
  local g, sv, cp = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
  if g > 0 then
    return string.format("%dg %ds %dc", g, sv, cp)
  elseif sv > 0 then
    return string.format("%ds %dc", sv, cp)
  end
  return string.format("%dc", cp)
end

-- The last seven days for a character record: time played, sessions,
-- levels gained, gold change, dungeons and deaths. The open session counts
-- up to now.
local function week(c)
  local since, t = now() - WEEK, now()
  local w = { seconds = 0, sessions = 0, levels = 0, dungeons = 0, deaths = 0, gold = nil }
  local first, last
  for _, s in ipairs(c.sessions or {}) do
    local stop = s.logout or (s == session and t) or nil
    if s.login and stop and stop >= since then
      w.sessions = w.sessions + 1
      w.seconds = w.seconds + (stop - math.max(s.login, since))
      if s.login >= since and s.money_start and not first then first = s.money_start end
      last = s.logout and s.money_end or (s == session and c.money) or last
    end
  end
  if first and last then w.gold = last - first end
  for _, l in ipairs(c.levels or {}) do if (l.at or 0) >= since then w.levels = w.levels + 1 end end
  for _, d in ipairs(c.dungeons or {}) do if (d.entered or 0) >= since then w.dungeons = w.dungeons + 1 end end
  for _, d in ipairs(c.deaths or {}) do if (d.at or 0) >= since then w.deaths = w.deaths + 1 end end
  return w
end

local function playedOf(c)
  if c == char then
    return playedNow()
  end
  return c.played and c.played.total or nil
end

local function ago(t)
  if not t then return "never" end
  local d = now() - t
  if d < 60 then return "just now" end
  return duration(d) .. " ago"
end

local function version()
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  return get and get(ADDON or "ForeverLogbook", "Version") or "?"
end

-- The panel's text, built fresh each time it opens.
local function report()
  local db, lines = ForeverLogbookDB, {}
  local function add(fmt, ...) lines[#lines + 1] = select("#", ...) > 0 and string.format(fmt, ...) or fmt end
  local count = 0
  for _ in pairs(db.characters) do count = count + 1 end
  local status = string.format("Logging %s. %d character%s in the logbook. Version %s.",
    fullName(char), count, count == 1 and "" or "s", version())

  add("|cffffd100This character|r")
  local race, class = UnitRace("player"), UnitClass("player") -- localized names, not the saved tokens
  add("%s, level %d %s %s", fullName(char), char.level or 0, race or "", class or "")
  local played = playedNow()
  if played then
    add("Played %s; this level %s", duration(played), duration((char.played.level or 0) + (played - char.played.total)))
  else
    add("Played time not known yet (/flog played asks)")
  end
  if session then add("This session %s", duration(now() - session.login)) end
  add(IsResting() and "Resting now: logging out here earns rested XP at the full rate"
    or "Not resting: log out in an inn or a city for full-rate rested XP")
  if char.xp and char.xp.max and char.xp.max > 0 then
    add("XP %d / %d; rested %d (%d%% of a level)%s", char.xp.current or 0, char.xp.max, char.xp.rested or 0,
      math.floor(100 * (char.xp.rested or 0) / char.xp.max + 0.5), char.xp.resting and ", resting" or "")
  end
  local w = week(char)
  add(" ")
  add("|cffffd100Last 7 days|r")
  add("%s played over %d session%s; %d level%s gained", duration(w.seconds), w.sessions, w.sessions == 1 and "" or "s",
    w.levels, w.levels == 1 and "" or "s")
  if w.gold then add("Gold %s%s", w.gold < 0 and "-" or "+", coins(w.gold)) end
  add("%d dungeon visit%s, %d death%s", w.dungeons, w.dungeons == 1 and "" or "s", w.deaths, w.deaths == 1 and "" or "s")
  add(" ")
  add("|cffffd100All time|r")
  local function n(count, word) return string.format("%d %s%s", count, word, count == 1 and "" or "s") end
  add("%s, %s, %s, %s logged; gold %s", n(#char.sessions, "session"), n(#char.levels, "level-up"),
    n(#char.dungeons, "dungeon visit"), n(#char.deaths, "death"), coins(char.money))

  local all, total, gold = {}, 0, 0
  for _, c in pairs(db.characters) do
    all[#all + 1] = c
    total = total + (playedOf(c) or 0)
    gold = gold + (c.money or 0)
  end
  table.sort(all, function(a, b)
    if a == char then return true elseif b == char then return false end
    return (a.updated or 0) > (b.updated or 0)
  end)
  add(" ")
  add("|cffffd100All characters|r  (%s played, %s gold)", duration(total), coins(gold))
  for _, c in ipairs(all) do
    local p = playedOf(c)
    add("%s, level %d: %s played, %s", fullName(c), c.level or 0, p and duration(p) or "?",
      c == char and "playing now" or ("last seen " .. ago(c.updated)))
  end
  return status, table.concat(lines, "\n")
end

local panel, category
local function refreshPanel()
  if panel and char then
    local status, body = report()
    panel.status:SetText(status)
    panel.body:SetText(body)
    panel.greet:SetChecked(ForeverLogbookDB.options.login_line ~= false)
    panel.rest:SetChecked(ForeverLogbookDB.options.resting_alerts ~= false)
  end
end

local function makePanel()
  if panel then return end
  panel = CreateFrame("Frame")
  panel.name = "Forever Logbook"
  local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText("Forever Logbook")
  panel.status = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  panel.status:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
  panel.greet = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  panel.greet:SetPoint("TOPLEFT", panel.status, "BOTTOMLEFT", -4, -8)
  local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  label:SetPoint("LEFT", panel.greet, "RIGHT", 4, 0)
  label:SetText("Say hello in chat a few seconds after login")
  panel.greet:SetScript("OnClick", function(self)
    ForeverLogbookDB.options.login_line = self:GetChecked() and true or false
  end)
  panel.rest = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  panel.rest:SetPoint("TOPLEFT", panel.greet, "BOTTOMLEFT", 0, -2)
  local restLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  restLabel:SetPoint("LEFT", panel.rest, "RIGHT", 4, 0)
  restLabel:SetText("Tell me when I start or stop resting (inns and cities)")
  panel.rest:SetScript("OnClick", function(self)
    ForeverLogbookDB.options.resting_alerts = self:GetChecked() and true or false
  end)
  panel.body = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  panel.body:SetPoint("TOPLEFT", panel.rest, "BOTTOMLEFT", 4, -12)
  panel.body:SetWidth(580)
  panel.body:SetJustifyH("LEFT")
  panel.body:SetJustifyV("TOP")
  panel:SetScript("OnShow", refreshPanel)
  if Settings and Settings.RegisterCanvasLayoutCategory then
    category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
  end
end

local function openPanel()
  makePanel()
  if category and Settings and Settings.OpenToCategory then
    Settings.OpenToCategory(category:GetID())
  elseif InterfaceOptionsFrame_OpenToCategory then
    InterfaceOptionsFrame_OpenToCategory(panel)
    InterfaceOptionsFrame_OpenToCategory(panel) -- the old panel needs two calls to land on it
  end
  refreshPanel()
end

-- Resting alerts (#13): WoW only marks resting with a small portrait icon.
-- Say so when it starts or stops, once the new state has held for 2 seconds
-- (walking along a town's edge flips it back and forth).
local announced -- the resting state last announced (or seen at login)
local RESTING_ON = "Resting: log out here for full-rate rested XP"
local RESTING_OFF = "No longer resting"

local function restingChanged()
  local want = IsResting() and true or false
  C_Timer.After(2, function()
    local still = IsResting() and true or false
    if still ~= want or want == announced then
      return
    end
    announced = want
    if ForeverLogbookDB.options.resting_alerts == false then
      return
    end
    local text = want and RESTING_ON or RESTING_OFF
    if UIErrorsFrame then
      UIErrorsFrame:AddMessage(text, 0.62, 0.83, 1.0)
    end
    say(text)
  end)
end

local function loginLine()
  if not char or ForeverLogbookDB.options.login_line == false then
    return
  end
  local w = week(char)
  say(string.format("logging %s, level %d · %s this week%s · /flog options", fullName(char), char.level or 0,
    duration(w.seconds), IsResting() and " · resting" or ""))
end

SLASH_FOREVERLOGBOOK1 = "/flog"
SlashCmdList.FOREVERLOGBOOK = function(msg)
  msg = strlower(strtrim(msg or ""))
  if not char then
    return
  end
  if msg == "" or msg == "show" then
    summary()
  elseif msg == "options" or msg == "stats" then
    openPanel()
  elseif msg == "played" then
    requestPlayed()
    say("Asked the server for /played; /flog shows it in a moment.")
  elseif msg == "dungeons" then
    for i = math.max(1, #char.dungeons - 4), #char.dungeons do
      local d = char.dungeons[i]
      local mins = d.left and math.floor((d.left - d.entered) / 60) or nil
      say(string.format("%s, %s, level %d%s", d.name or "?", date("%Y-%m-%d", d.entered), d.level or 0,
        mins and (", " .. mins .. " min") or ", still inside"))
    end
  else
    say("/flog: summary; /flog options: stats and settings; /flog played: refresh /played; /flog dungeons: last five dungeon visits")
  end
end

frame:SetScript("OnEvent", function(_, event, ...)
  if event == "PLAYER_LOGIN" then
    setupCharacter()
    startSession()
    makePanel()
    announced = IsResting() and true or false -- the login line covers the starting state
    C_Timer.After(5, loginLine)
    -- The game's own login /played usually arrives first; ask only if not.
    C_Timer.After(15, function()
      if session and not session.played_start then
        requestPlayed()
      end
    end)
  elseif not char then
    return
  elseif event == "TIME_PLAYED_MSG" then
    local total, thisLevel = ...
    char.played.total, char.played.level, char.played.at = total, thisLevel, now()
    if session and not session.played_start then
      session.played_start = total
    end
    local last = char.levels[#char.levels]
    if last and now() - last.at < 120 then -- a real answer beats the estimate
      last.played = total
    end
  elseif event == "PLAYER_LEVEL_UP" then
    local level = ...
    -- Estimate /played instead of asking, so nothing prints mid-play.
    local played = playedNow()
    push(char.levels, { level = level, at = now(), zone = zone(), played = played })
    char.level = level
    if played then
      char.played.total, char.played.level, char.played.at = played, 0, now()
    end
  elseif event == "PLAYER_XP_UPDATE" or event == "UPDATE_EXHAUSTION" or event == "PLAYER_MONEY"
    or event == "PLAYER_UPDATE_RESTING" then
    snapshot()
    if event == "PLAYER_UPDATE_RESTING" then
      restingChanged()
    end
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    checkInstance()
  elseif event == "PLAYER_DEAD" then
    push(char.deaths, { at = now(), zone = zone(), level = UnitLevel("player"),
      dungeon = dungeon and dungeon.name or nil })
  elseif event == "PLAYER_LOGOUT" then
    closeSession()
  end
end)

for _, e in ipairs({ "PLAYER_LOGIN", "TIME_PLAYED_MSG", "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE",
  "UPDATE_EXHAUSTION", "PLAYER_MONEY", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_DEAD",
  "PLAYER_UPDATE_RESTING", "PLAYER_LOGOUT" }) do
  frame:RegisterEvent(e)
end
