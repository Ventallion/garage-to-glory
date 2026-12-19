# Garage to Glory

A game studio tycoon for PC and Steam. You start in a garage in 1972 and build a studio, and later a franchise and media empire, up to 2026.

This is **slice 0.1**: the core loop with placeholder screens. You plan a game, build it in three phases, get it reviewed, watch it sell, and do it again. You can hire up to 2 people in the garage.

## Open it in Godot

1. Install **Godot 4.8** (the standard build, not .NET) from [godotengine.org/download](https://godotengine.org/download).
2. Clone this repository, for example with [GitHub Desktop](https://desktop.github.com/): File > Clone repository > `garage-to-glory`.
3. In the Godot Project Manager, click **Import**, pick `project.godot` in the cloned folder, then **Import & Edit**.
4. Press **F5** (or the play button) to run the game.

## How to play slice 0.1

- **Plan:** pick a topic, genre, platform and size, then start development. Time keeps running, and rent comes due each month.
- **Build:** before each of the 3 phases, use the sliders to split effort across that phase's three areas. Different genres need different areas.
- **Release:** polish to remove bugs, or release now. Four outlets review it, and the screen shows every reason behind the score.
- **Grow:** research points from each release unlock topics, a new genre, medium-sized games, marketing and tools. Hire up to 2 people when you can pay them.
- **Lose:** four months in a row in the red closes the studio.

## Project layout

| Folder | What is in it |
| --- | --- |
| `assets/polyhaven/` | CC0 models and textures from Poly Haven for the 3D garage view, with credits in its README |
| `data/` | Topics, genres, platforms, review outlets, research, balance numbers and the inflation table, all JSON, so mods can change them |
| `src/sim/` | The rules of the game, with no UI. `simulation.gd` holds the whole game state as one dictionary that saves to JSON |
| `src/ui/` | Placeholder screens built from plain Godot controls |
| `tests/` | Headless tests, a UI click-through, bot playtests and a screenshot tool |

## Money and history

Prices in `data/` are in 1972 dollars. Each year they are scaled by the real US consumer price index (CPI-U annual averages from the Bureau of Labor Statistics, through the [datasets/cpi-us](https://github.com/datasets/cpi-us) mirror), so costs rise the way they did in history. Platforms, outlets and studios are fictional.

Most balance numbers in `data/balance.json` and the match tables are guesses, tuned by the bot playtests below.

## Tests

```sh
GODOT=/path/to/godot tests/run.sh                                              # simulation tests
godot --headless --path . --script res://tests/ui_smoke.gd                     # clicks through the UI
godot --headless --path . --script res://tests/bot_playtest.gd                 # balance check
godot --path . --script res://tests/screenshots.gd -- /some/folder             # screenshots (needs a display)
```

Bot playtest, 20 runs each from 1972 to 1986:

- **Random bot:** goes bankrupt in all 20 runs, in 1974 or 1975.
- **Smart bot** (knows the hidden match table, which a real player has to learn): never goes bankrupt and has about $10 million by 1986.

## Exporting

The game reads its `data/*.json` files at run time. When you set up an export preset, add `data/*.json` under **Resources > Filters to export non-resource files** or the exported game won't find them.

## Not in slice 0.1

The office and bigger teams, assigning staff to tasks, turning points, the full research tree, franchises and media studios (manga first), your own consoles, art and sound, Steam features and multiplayer. These come in later slices.
