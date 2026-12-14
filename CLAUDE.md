# Forever Logbook

A WoW Forever addon (Lua 5.1, the game's WoW API) that logs /played, sessions, level-ups, dungeons, deaths, XP and gold to its saved-variables file, for tools outside the game to read. Public repo: write commits, issues and docs for strangers.

## Vault

- Vault: `~/src/cvs/vault`, or `~/Dropbox/cvs/vault` on a machine not switched to the git-only vault yet (GitHub: `curtisspendlove/cvs-vault`)
- Persona: Knight of the Old Code; git identity: kotoc
- Registry row: `projects/_project-index.md` in the vault
- Vault notes: `notes/wow-forever.md`; tasks in `tasks/portfolio.md` (WoW Forever Logbook addon)

## Build and test

- Syntax check: `luac5.1 -p ForeverLogbook/ForeverLogbook.lua`
- Tests: `lua5.1 tests/run.lua` (the addon against a small fake WoW API through a scripted session; CI runs both on every push)
- In game: copy `ForeverLogbook/` into `World of Warcraft/_forever_/Interface/AddOns/`. The saved file is `WTF/Account/<ACCOUNT>/SavedVariables/ForeverLogbook.lua`.

## Rules

- Lua 5.1 only, no external libraries: WoW's client runs 5.1.
- The addon makes no network calls and talks to no other players. Keep it that way.
- omarchy-custom's `wow-status --logbook` reads the saved file into the vault. A change to the saved format needs a matching change there.
- Note user-facing changes in `CHANGELOG.md`.
