-- Forever Logbook: a quiet logbook for every character in WoW Forever.
--
-- It records, per character, into the ForeverLogbookDB saved variable:
--   played    /played totals (all time and this level), from the game's
--             own /played at login, estimated from the clock in between
--   sessions  one row per login: start and end time, level, played time
--             and gold at each end, and where you logged out (zone,
--             subzone, map and x, y)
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

-- Where the player stands: zone, subzone ("Goldshire", "" in open country),
-- the map ID and x, y on that map as percentages to one decimal, the way
-- map addons show them (#31). Inside instances the game gives no position,
-- so map, x and y come back nil there.
local function round1(v)
  return math.floor(v * 1000 + 0.5) / 10
end

local function location()
  local loc = { zone = zone(), subzone = GetSubZoneText and GetSubZoneText() or "" }
  if C_Map and C_Map.GetBestMapForUnit then
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if pos then
      local x, y = pos.x, pos.y
      if pos.GetXY then
        x, y = pos:GetXY()
      end
      loc.map, loc.x, loc.y = map, x, y
    end
  elseif GetPlayerMapPosition then -- older clients without C_Map
    loc.x, loc.y = GetPlayerMapPosition("player")
  end
  if not loc.x or not loc.y or (loc.x == 0 and loc.y == 0) then -- 0, 0 means unknown
    loc.map, loc.x, loc.y = nil, nil, nil
  else
    loc.x, loc.y = round1(loc.x), round1(loc.y)
  end
  return loc
end

-- The last location read during play. By PLAYER_LOGOUT the client still
-- names the zone but no longer gives a position (found in game for #31),
-- the way it answers 0 for gold and XP (#1), so logout falls back to this.
-- A 5-second ticker keeps it close to where you actually stop.
local lastLocation, locationTicker

local function noteLocation()
  local loc = location()
  if loc.zone ~= "" then
    lastLocation = loc
  end
  return loc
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
  noteLocation()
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
  -- Read where we are now; if the client has already gone blank, use the
  -- last place read during play.
  local loc, last = location(), lastLocation
  if last and loc.zone == "" then
    loc = last
  elseif last and not loc.x and last.x and last.zone == loc.zone then
    loc.map, loc.x, loc.y = last.map, last.x, last.y
  end
  session.zone, session.subzone = loc.zone, loc.subzone
  session.map, session.x, session.y = loc.map, loc.x, loc.y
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

-- The options page (#11), punched up (#14): a header, a character card with
-- an XP bar, two stat columns and a scrolling list of every character.
-- Everything is filled in fresh each time the page opens.

local GOLD, GREY, GREEN, BLUE = "|cffffd100", "|cff9d9d9d", "|cff4cd964", "|cff9fd3ff"
local ROW_HEIGHT, LIST_HEIGHT, WIDTH = 16, 150, 600

local function plural(count, word)
  return string.format("%d %s%s", count, word, count == 1 and "" or "s")
end

local function number(n)
  local s = tostring(math.floor(n or 0))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end

local function classColour(class)
  local c = RAID_CLASS_COLORS and class and RAID_CLASS_COLORS[class]
  if not c then return "|cffffffff" end
  if c.colorStr then return "|c" .. c.colorStr end
  return string.format("|cff%02x%02x%02x", (c.r or 1) * 255, (c.g or 1) * 255, (c.b or 1) * 255)
end

local function coloured(c, text)
  return classColour(c.class) .. text .. "|r"
end

-- The page's numbers, in the order the page shows them; tests read this too.
local function report()
  local db = ForeverLogbookDB
  local r = { count = 0, characters = {}, total = 0, gold = 0 }
  for _, c in pairs(db.characters) do
    r.count = r.count + 1
    r.characters[#r.characters + 1] = c
    r.total = r.total + (playedOf(c) or 0)
    r.gold = r.gold + (c.money or 0)
  end
  table.sort(r.characters, function(a, b)
    if a == char then return true elseif b == char then return false end
    return (a.updated or 0) > (b.updated or 0)
  end)
  r.status = string.format("%s●|r Logging %s · %s", GREEN, fullName(char), plural(r.count, "character"))
  r.version = "Version " .. version()

  local race, class = UnitRace("player"), UnitClass("player") -- localized names, not the saved tokens
  r.name = coloured(char, fullName(char))
  r.who = string.format("Level %d %s %s", char.level or 0, race or "", class or "")
  r.resting = IsResting() and (BLUE .. "Resting|r: log out here for full-rate rested XP")
    or (GREY .. "Not resting|r: log out in an inn or a city for full-rate rested XP")

  local xp = char.xp
  if xp and xp.max and xp.max > 0 then
    r.xp = { current = xp.current or 0, max = xp.max, rested = xp.rested or 0 }
    r.xpText = string.format("%s / %s XP · %s rested (%d%% of a level)", number(r.xp.current), number(xp.max),
      number(r.xp.rested), math.floor(100 * r.xp.rested / xp.max + 0.5))
  end

  local played, left = playedNow(), {}
  left[#left + 1] = GOLD .. "Played|r"
  if played then
    left[#left + 1] = "Total " .. duration(played)
    left[#left + 1] = "This level " .. duration((char.played.level or 0) + (played - char.played.total))
  else
    left[#left + 1] = GREY .. "Not known yet (/flog played asks)|r"
  end
  if session then left[#left + 1] = "This session " .. duration(now() - session.login) end
  left[#left + 1] = " "
  left[#left + 1] = GOLD .. "All time|r"
  left[#left + 1] = plural(#char.sessions, "session") .. ", " .. plural(#char.levels, "level-up")
  left[#left + 1] = plural(#char.dungeons, "dungeon visit") .. ", " .. plural(#char.deaths, "death")
  left[#left + 1] = "Gold " .. coins(char.money)
  r.left = table.concat(left, "\n")

  local w, right = week(char), {}
  right[#right + 1] = GOLD .. "Last 7 days|r"
  right[#right + 1] = duration(w.seconds) .. " over " .. plural(w.sessions, "session")
  right[#right + 1] = plural(w.levels, "level") .. " gained"
  if w.gold then right[#right + 1] = "Gold " .. (w.gold < 0 and "-" or "+") .. coins(w.gold) end
  right[#right + 1] = plural(w.dungeons, "dungeon visit") .. ", " .. plural(w.deaths, "death")
  r.right = table.concat(right, "\n")

  r.listTitle = string.format("%sAll characters|r  %s%s played · %s|r", GOLD, GREY, duration(r.total), coins(r.gold))
  r.rows = {}
  for _, c in ipairs(r.characters) do
    local p = playedOf(c)
    r.rows[#r.rows + 1] = {
      name = coloured(c, fullName(c)),
      level = "Level " .. (c.level or 0),
      played = p and duration(p) or "?",
      seen = c == char and (GREEN .. "playing now|r") or (GREY .. "last seen " .. ago(c.updated) .. "|r"),
    }
  end
  return r
end

local panel, category

local function text(parent, font, justify)
  local fs = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
  fs:SetJustifyH(justify or "LEFT")
  return fs
end

local function checkbox(parent, label, option)
  local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  local l = text(parent)
  l:SetPoint("LEFT", box, "RIGHT", 2, 0)
  l:SetText(label)
  box:SetScript("OnClick", function(self)
    ForeverLogbookDB.options[option] = self:GetChecked() and true or false
  end)
  box.option = option
  return box
end

local function xpBar(parent)
  -- Rested XP shows as a lighter band past the XP, like the game's own bar.
  local back = CreateFrame("StatusBar", nil, parent)
  back:SetSize(WIDTH, 16)
  back:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  back:SetStatusBarColor(0.0, 0.39, 0.88, 0.45)
  local bg = back:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.5)
  local bar = CreateFrame("StatusBar", nil, back)
  bar:SetAllPoints()
  bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  bar:SetStatusBarColor(0.58, 0.0, 0.55)
  back.label = text(bar, "GameFontHighlightSmall", "CENTER")
  back.label:SetPoint("CENTER")
  back.bar = bar
  return back
end

local function listRow(parent, i)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(WIDTH - 30, ROW_HEIGHT)
  row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
  row.name = text(row); row.name:SetPoint("LEFT", 4, 0)
  row.level = text(row, "GameFontHighlightSmall"); row.level:SetPoint("LEFT", 230, 0)
  row.played = text(row, "GameFontHighlightSmall"); row.played:SetPoint("LEFT", 300, 0)
  row.seen = text(row, "GameFontHighlightSmall"); row.seen:SetPoint("LEFT", 400, 0)
  if i % 2 == 0 then
    local stripe = row:CreateTexture(nil, "BACKGROUND")
    stripe:SetAllPoints()
    stripe:SetColorTexture(1, 1, 1, 0.04)
  end
  return row
end

local function refreshPanel()
  if not (panel and char) then return end
  local r = report()
  panel.report = r
  panel.status:SetText(r.status)
  panel.version:SetText(r.version)
  for _, box in ipairs(panel.boxes) do
    box:SetChecked(ForeverLogbookDB.options[box.option] ~= false)
  end
  panel.charName:SetText(r.name)
  panel.who:SetText(r.who)
  panel.resting:SetText(r.resting)
  if r.xp then
    panel.xp:Show()
    panel.xp:SetMinMaxValues(0, r.xp.max)
    panel.xp:SetValue(math.min(r.xp.max, r.xp.current + r.xp.rested))
    panel.xp.bar:SetMinMaxValues(0, r.xp.max)
    panel.xp.bar:SetValue(r.xp.current)
    panel.xp.label:SetText(r.xpText)
  else
    panel.xp:Hide()
  end
  panel.left:SetText(r.left)
  panel.right:SetText(r.right)
  panel.listTitle:SetText(r.listTitle)
  for i, data in ipairs(r.rows) do
    local row = panel.rows[i] or listRow(panel.list, i)
    panel.rows[i] = row
    row.name:SetText(data.name)
    row.level:SetText(data.level)
    row.played:SetText(data.played)
    row.seen:SetText(data.seen)
    row:Show()
  end
  for i = #r.rows + 1, #panel.rows do panel.rows[i]:Hide() end
  panel.list:SetHeight(math.max(1, #r.rows * ROW_HEIGHT))
end

local function makePanel()
  if panel then return end
  panel = CreateFrame("Frame")
  panel.name = "Forever Logbook"
  panel.rows, panel.boxes = {}, {}

  local icon = panel:CreateTexture(nil, "ARTWORK")
  icon:SetSize(36, 36)
  icon:SetPoint("TOPLEFT", 16, -16)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
  local title = text(panel, "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
  title:SetText("Forever Logbook")
  panel.version = text(panel, "GameFontDisableSmall")
  panel.version:SetPoint("LEFT", title, "RIGHT", 8, 0)
  panel.status = text(panel, "GameFontHighlightSmall")
  panel.status:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)

  local greet = checkbox(panel, "Say hello in chat a few seconds after login", "login_line")
  greet:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", -4, -10)
  local rest = checkbox(panel, "Tell me when I start or stop resting (inns and cities)", "resting_alerts")
  rest:SetPoint("TOPLEFT", greet, "BOTTOMLEFT", 0, 2)
  panel.boxes = { greet, rest }
  panel.greet, panel.rest = greet, rest

  panel.charName = text(panel, "GameFontNormalLarge")
  panel.charName:SetPoint("TOPLEFT", rest, "BOTTOMLEFT", 4, -14)
  panel.who = text(panel, "GameFontHighlightSmall")
  panel.who:SetPoint("LEFT", panel.charName, "RIGHT", 8, 0)
  panel.resting = text(panel, "GameFontHighlightSmall")
  panel.resting:SetPoint("TOPLEFT", panel.charName, "BOTTOMLEFT", 0, -4)
  panel.xp = xpBar(panel)
  panel.xp:SetPoint("TOPLEFT", panel.resting, "BOTTOMLEFT", 0, -8)

  panel.left = text(panel)
  panel.left:SetPoint("TOPLEFT", panel.xp, "BOTTOMLEFT", 0, -12)
  panel.left:SetWidth(WIDTH / 2 - 10)
  panel.left:SetJustifyV("TOP")
  panel.right = text(panel)
  panel.right:SetPoint("TOPLEFT", panel.xp, "BOTTOMLEFT", WIDTH / 2, -12)
  panel.right:SetWidth(WIDTH / 2 - 10)
  panel.right:SetJustifyV("TOP")

  panel.listTitle = text(panel)
  panel.listTitle:SetPoint("TOPLEFT", panel.xp, "BOTTOMLEFT", 0, -150)
  local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", panel.listTitle, "BOTTOMLEFT", 0, -6)
  scroll:SetSize(WIDTH - 24, LIST_HEIGHT)
  panel.list = CreateFrame("Frame", nil, scroll)
  panel.list:SetSize(WIDTH - 30, 1)
  scroll:SetScrollChild(panel.list)

  panel:SetScript("OnShow", refreshPanel)
  if Settings and Settings.RegisterCanvasLayoutCategory then
    category = Settings.RegisterCanvasLayoutCategory(panel, "Forever Logbook")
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
    if not locationTicker and C_Timer.NewTicker then
      locationTicker = C_Timer.NewTicker(5, noteLocation)
    end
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
    noteLocation()
  elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
    noteLocation()
  elseif event == "PLAYER_DEAD" then
    push(char.deaths, { at = now(), zone = zone(), level = UnitLevel("player"),
      dungeon = dungeon and dungeon.name or nil })
  elseif event == "PLAYER_LOGOUT" then
    closeSession()
  end
end)

for _, e in ipairs({ "PLAYER_LOGIN", "TIME_PLAYED_MSG", "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE",
  "UPDATE_EXHAUSTION", "PLAYER_MONEY", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED",
  "ZONE_CHANGED_INDOORS", "PLAYER_DEAD",
  "PLAYER_UPDATE_RESTING", "PLAYER_LOGOUT" }) do
  frame:RegisterEvent(e)
end
