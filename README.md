<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/kotoc-mark.svg">
    <img src=".github/assets/kotoc-mark-light.svg" alt="Knight of the Old Code: a heater shield holding a terminal prompt" width="64">
  </picture>
</p>

<h1 align="center">Forever Logbook</h1>

<p align="center">A quiet logbook for every WoW Forever character.</p>

<p align="center">A <a href="https://github.com/knightoftheoldcode">Knight of the Old Code</a> project · <a href="https://knightoftheoldcode.dev">knightoftheoldcode.dev</a></p>

---

A quiet logbook for every character in WoW Forever. It notes your /played time, each play session, every level-up, your dungeon runs and deaths, and your latest XP and gold. Solo, duo or with a group.

It stays out of your way: one short hello in chat after login and a note when you start or stop resting (you can turn either off), and a page in Options > AddOns with your stats. It never hides or changes the game's own chat. It writes everything to its saved-variables file, where you can read it in game, or with your own tools outside the game: a spreadsheet, a script, a desktop widget. That last part is why it exists: other journal addons show your history inside WoW, and this one keeps it somewhere your other tools can reach.

Nothing leaves your computer. The addon makes no network calls and talks to no other players.

## Install

1. Download this repository (Code → Download ZIP) or a release.
2. Copy the `ForeverLogbook` folder into `World of Warcraft/_forever_/Interface/AddOns/`.
3. Log in. It starts logging right away and takes your played time from the /played the game prints at login (it asks the server itself only if that hasn't come within 15 seconds).

## Commands

| Command | What it does |
|---|---|
| `/flog` | This character's summary: played time (total and this level), this session, whether you're resting and how much rested XP is banked, the last level-up, and how much is logged |
| `/flog options` | Open the Forever Logbook page in Options > AddOns: this character's stats (played, this session, XP and rested XP, the last 7 days, all-time counts), every character with level, played time and when it was last seen, and the login line setting. `/flog stats` does the same |
| `/flog played` | Ask the server for a fresh /played (it prints in chat as usual) |
| `/flog dungeons` | The last five dungeon visits |
| `/flog help` | The list above |

## Options

Options > AddOns > Forever Logbook (or `/flog options`) shows that it's logging, which version is running, and the stats above. It also says whether you're resting right now. Two settings, saved for the whole account in `ForeverLogbookDB.options`:

| Setting | Default | What |
|---|---|---|
| Say hello in chat a few seconds after login (`login_line`) | on | One line: "logging Name Surname, level 14 · 2h 10m this week · resting · /flog options" ("resting" only when you are) |
| Tell me when I start or stop resting (`resting_alerts`) | on | WoW only marks resting with a small icon on your portrait. This says "Resting: log out here for full-rate rested XP" or "No longer resting" in the middle of the screen and in chat, once the change has held for 2 seconds, so walking along a town's edge stays quiet |

## What it records

Per character, in the `ForeverLogbookDB` saved variable. WoW Forever characters have a surname and no realm, so each record is keyed `Name Surname` (`Tricorius Moonblade`); if the game ever reports a realm, it's added as `Name Surname-Realm`.

| Field | What |
|---|---|
| `name`, `surname`, `class`, `race`, `faction`, `level` | Who |
| `realm` | Only when the game reports one (WoW Forever doesn't) |
| `played` | `{total, level, at}`: played seconds (all time, this level) as of `at`: the last /played answer, or the estimate taken at a level-up |
| `xp` | `{current, max, rested, resting, at}`: `rested` is the rested XP bonus left; `resting` is true in an inn or capital, where rested XP grows about four times faster while logged out; `at` is when these were read (the last read during play, never at logout) |
| `money` | Gold in copper |
| `sessions[]` | `{login, logout, level_start, level_end, money_start, money_end, played_start, played_end, zone, subzone, map, x, y}`: where you logged out is `zone`, `subzone` (`""` in open country), `map` (the game's map ID) and `x`, `y` on that map as percentages to one decimal, like map addons show them. Inside instances the game gives no position, so `map`, `x` and `y` are left out |
| `levels[]` | `{level, at, zone, played}` (`played` is estimated from the clock at the level-up; the addon doesn't ask the server mid-play) |
| `dungeons[]` | `{name, instance_id, kind, difficulty, difficulty_id, entered, left, level, level_end, group}` |
| `deaths[]` | `{at, zone, level, dungeon}` |
| `updated` | When the record last changed |

Times are Unix seconds from your computer's clock. Each list keeps its newest 500 rows. The top level carries `schema = 2`; it only goes up when a change would break a reader. Schema 1 (the first build) keyed records `Name-Surname` and saved the surname as `realm`; the addon moves such records to the new key the first time it loads.

## Reading it outside the game

WoW writes the file when you log out or `/reload`:

```
World of Warcraft/_forever_/WTF/Account/<ACCOUNT>/SavedVariables/ForeverLogbook.lua
```

It's a Lua table (`ForeverLogbookDB = { ... }`). Any Lua can `dofile` it; other languages can use a small Lua-table parser.

## Limits

- A `/reload` counts as a logout and a new login, so it starts a new session row.
- Played time between /played answers is estimated from the clock (`played_end` at logout is the last answer plus the time since).
- Deaths record where, not who killed you.
- By the time you log out, the game still names the zone but no longer gives a position, so `x` and `y` come from the last reading during play. The addon reads your position every 5 seconds, so it's at most a few steps off.
- The addon only knows what happens while it's installed; it can't backfill earlier play.

## Development

`tests/run.lua` runs the addon against a small fake WoW API through a scripted session (login, /played, a dungeon with a death, a level-up, logout, a second login) and checks every field:

```
lua5.1 tests/run.lua
```

CI runs it on every push.

## License

MIT. See [LICENSE](LICENSE).
