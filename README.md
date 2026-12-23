# Journal for VanaClient XIFO

Objective is to use the existing quest data/tracking and port it over as an add-on to Vanaclient XIFO build for https://gitlab.com/pplude/vana-client-xifo

Journal add-on based on https://github.com/Kxteel/ffxi-journal

Journal-Era data applied from https://github.com/Hurami89/xi-forever-offline

<img width="1253" height="978" alt="Screenshot_20261222_181929" src="https://github.com/user-attachments/assets/8b452e5c-9294-4cff-b06a-53b2ab2c36ae" />

## What it is

A native Lua mod for [vana-client](https://gitlab.com/pplude/vana-client-xifo) — the client built for XI: Forever Offline — ported from the Journal add-on (0.4.7) written for Ashita. It runs inside the client's own mod system: no Ashita, no external tools, no DLL injection.

The port carries the era's content only — the base game, Zilart, Chains of Promathia and Treasures of Aht Urhgan. Everything after ToAU is filtered out by `data/era.lua`, the same era filter the XI: Forever Offline launcher applies to the add-on.

## Features

- **The journal sheet** — the missions and the quests of the era, each with its steps, the ones under way marked; a search; notes; pins.
- **A checklist you tick off** — your own progress, independent of what the server has sent; a tick propagates to every window.
- **The tracker window** — the pinned entries and the step each one is waiting for, standing with the HUD.
- **The compass** — points at the NPC the current step waits for (a step naming several points at the one standing in your zone), with its distance and the point of it in a window, a ring and the quest's name over it in the world, and an arrow on the ground towards spots the game data keeps. The name grows as you come close, and the marks follow moving NPCs smoothly.
- **Quest marks** — the givers of the quests still to come marked in the world with a yellow ring and the quest's name over it — prerequisite-aware, so only quests you can actually take are shown — toggleable.
- **Alerts** — lines in the chat log when you enter a zone with a quest under way there, finish one, or gather an item a quest under way wants.
- **Spanish quest steps** — the add-on's translation, switchable in the mod's settings.

## Installation

1. Make the folder `~/.local/share/vana-client/mods/journal/` — the client's mod directory.
2. Copy the mod into it: the `.lua` files, `mod.toml` and the whole `data/` folder from this repository's root. (`tests/` and this README are not needed in game.)
3. Start the client, or reload mods. The Journal appears in the mod list and under `//journal`.

## Commands

| Command | What it does |
| --- | --- |
| `//journal` | Opens the Journal: the missions and the quests, with their steps. |
| `//journal missions` | Opens the Journal on the missions. |
| `//journal quests` | Opens the Journal on the quests. |
| `//journal tracker` | Shows or hides the tracker window with the pinned entries. |
| `//journal compass` | Shows or hides the compass window: the NPC a step waits for, its distance and the point of it, and its mark over it in the world. Set the target from a quest or mission's sheet. |
| `//journal done` | Ticks off the step the compass target waits for, as the compass window's Done button does. |
| `//journal questmarks` | Shows or hides the quest marks in the world: the givers of the quests still to come, each with a yellow ring and the quest's name over it. |
| `//journal status` | Where the Journal stands: what the server has sent, and what is under way. |

## Settings

In the client's mod settings, under *Misc.*: the tracker window, the alerts, whether the lists show the entries not under way, and the quest step language (English or Spanish).

## Development

The mod is developed and tested offline, against stand-ins for the client's APIs — the tests load the real quest and mission data:

```
lua tests/test_journal.lua        (Lua 5.4 or later, from the repository root)
```

179 checks cover the packet tracking, the era filter, the data, the windows, the compass and the world marks.

## Licence

MIT — see [LICENSE](LICENSE).

The quest and mission data comes from Kxteel's [Journal add-on](https://github.com/Kxteel/ffxi-journal) (0.4.7), as shipped with XI: Forever Offline; the era filter from [xi-forever-offline](https://github.com/Hurami89/xi-forever-offline). Ported to vana-client for XIFO.
