# Changelog

## 1.0.0 (unreleased)

- Gold and XP are no longer saved as 0 at logout; logout keeps the last values read during play ([#1](https://github.com/knightoftheoldcode/forever-logbook/issues/1)).
- Surnames are saved as `surname`, not as the realm, and records are keyed `Name Surname`. Schema 2; schema 1 records move over on first load ([#3](https://github.com/knightoftheoldcode/forever-logbook/issues/3)).

First version: /played (asked quietly at login and after each level-up), sessions, level-ups, dungeon visits, deaths, XP and gold per character, `/flog` commands, and a test harness with a fake WoW API. Not yet tested in game.
