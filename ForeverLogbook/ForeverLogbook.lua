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
-- /flog shows this character's summary; /flog help lists the rest.

local SCHEMA = 2
local KEEP = 500 -- rows kept per list; the oldest go first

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
  local last = char.levels[#char.levels]
  if last then
    say(string.format("Last level-up: %d, %s, in %s", last.level, date("%Y-%m-%d %H:%M", last.at), last.zone or "?"))
  end
  say(string.format("%d sessions, %d level-ups, %d dungeon visits, %d deaths logged",
    #char.sessions, #char.levels, #char.dungeons, #char.deaths))
end

SLASH_FOREVERLOGBOOK1 = "/flog"
SlashCmdList.FOREVERLOGBOOK = function(msg)
  msg = strlower(strtrim(msg or ""))
  if not char then
    return
  end
  if msg == "" or msg == "show" then
    summary()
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
    say("/flog: summary; /flog played: refresh /played; /flog dungeons: last five dungeon visits")
  end
end

frame:SetScript("OnEvent", function(_, event, ...)
  if event == "PLAYER_LOGIN" then
    setupCharacter()
    startSession()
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
