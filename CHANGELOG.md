# Changelog

## 1.0.0 (unreleased)

- Sessions now save where you logged out: the subzone (`Goldshire`), the map ID, and x, y on the map, along with the zone ([#31](https://github.com/knightoftheoldcode/forever-logbook/issues/31)).
- The options page gets a proper look: a header with the book icon and version, the character in its class colour with a resting badge, an XP bar with rested XP, two stat columns, and a scrolling list of every character ([#14](https://github.com/knightoftheoldcode/forever-logbook/issues/14)).
- An Options > AddOns page (`/flog options`) with this character's stats, the last 7 days, and every character's level, played time and last seen, plus a short login line, on by default, that says it's logging ([#11](https://github.com/knightoftheoldcode/forever-logbook/issues/11)).
- Says when you start or stop resting, in the middle of the screen and in chat, since the portrait icon is easy to miss around starter towns; on by default; `/flog` says it too, with the rested XP banked ([#13](https://github.com/knightoftheoldcode/forever-logbook/issues/13)).
- XP now saves `resting` (in an inn or capital) and `at` (when it was read), so desktop tools can estimate rested XP while a character is logged out ([#9](https://github.com/knightoftheoldcode/forever-logbook/issues/9)).
- Gold and XP are no longer saved as 0 at logout; logout keeps the last values read during play ([#1](https://github.com/knightoftheoldcode/forever-logbook/issues/1)).
- Surnames are saved as `surname`, not as the realm, and records are keyed `Name Surname`. Schema 2; schema 1 records move over on first load ([#3](https://github.com/knightoftheoldcode/forever-logbook/issues/3)).
- The addon never touches chat. WoW Forever prints /played at every login, and the addon now reads that reply instead of asking at login and trying to hide the answer; it asks only if no reply comes within 15 seconds. Level-ups record an estimated /played instead of asking. Replaces the chat muting from [#4](https://github.com/knightoftheoldcode/forever-logbook/issues/4), which hid the game's login messages ([#7](https://github.com/knightoftheoldcode/forever-logbook/issues/7)).

First version: /played (asked quietly at login and after each level-up), sessions, level-ups, dungeon visits, deaths, XP and gold per character, `/flog` commands, and a test harness with a fake WoW API. Not yet tested in game.
