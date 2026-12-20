# Garage to Glory

A game studio tycoon for PC and Steam. You start in a garage in 1972 and build a studio, and later a franchise and media empire, up to 2026.

This is **slice 0.2**: the core loop over a full-screen 3D view of your studio, with corner menus in a soft, clean style. You plan a game, build it in three phases, get it reviewed, watch it sell, and do it again. You give each person a job, lease an office when you can afford it, keep the garage running as a second team, and arrange both rooms in build mode. Each corner button opens a bigger menu listing every feature planned for it, marked Ready, Planned or Idea; that list lives in `data/menus.json`.

## Open it in Godot

1. Install **Godot 4.8** (the standard build, not .NET) from [godotengine.org/download](https://godotengine.org/download).
2. Clone this repository, for example with [GitHub Desktop](https://desktop.github.com/): File > Clone repository > `garage-to-glory`.
3. In the Godot Project Manager, click **Import**, pick `project.godot` in the cloned folder, then **Import & Edit**.
4. Press **F5** (or the play button) to run the game.

## How to play slice 0.2

- **Plan:** pick a topic, genre, platform and size, then start development. Time keeps running, and rent comes due each month.
- **Build:** before each of the 3 phases, use the sliders to split effort across that phase's three areas. Different genres need different areas.
- **Release:** polish to remove bugs, or release now. Four outlets review it, and the screen shows every reason behind the score.
- **Team:** each person works as Design & Tech, Design, Tech, Polish (fixes bugs as you go) or Research (earns research points every week). Specialists get a bonus on their best skill.
- **Studios:** the garage has 3 desks. With enough cash and fans you can lease an office (up to 6 desks, monthly rent). The garage stays open, so two teams can make two games at once. Move people between studios from the Team panel. Once the office is yours you can rent the floors above it, one at a time (four floors in all, each the same size, each its own team with its own rent). Page Up and Page Down switch floors; the floors above the one on screen are hidden, dollhouse style.
- **Build mode:** buy desks and furniture, see a green or red preview of where it goes, click an item to move it, press R to turn it, or sell it. Every desk gets the current era's computer, and computers upgrade by themselves.
- **Grow:** research points from each release unlock topics, a new genre, medium-sized games, marketing and tools.
- **Graphics:** Low, Medium or High in the top bar. Low switches to the OpenGL renderer after a restart. High loads the 2k Poly Haven textures (about 2.2 GB of video memory); Medium and Low load the 1k set (about 650 MB).
- **Lose:** four months in a row in the red closes the studio.

## Project layout

| Folder | What is in it |
| --- | --- |
| `assets/polyhaven/` | CC0 models and textures from Poly Haven for the 3D studio, with credits in its README |
| `assets/quaternius/` | CC0 low-poly people by Quaternius, placeholders until the final character art |
| `data/` | Topics, genres, platforms, review outlets, research, balance numbers and the inflation table, all JSON, so mods can change them |
| `src/sim/` | The rules of the game, with no UI. `simulation.gd` holds the whole game state as one dictionary that saves to JSON |
| `src/ui/` | Screens built in code: `main.gd` (corner menus, build catalog) and `ui_theme.gd` (colours, Inter font, cards) |
| `assets/fonts/inter/` | Inter font, SIL Open Font License (`OFL.txt`) |
| `src/view3d/` | The 3D studio view: garage and office rooms, furniture and era computers, built from the sim's layout; `town.gd` builds the street around them (trees, hedges, houses, shops, lamps, cars) from merged simple shapes |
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
- **Smart bot** (knows the hidden match table, which a real player has to learn): never goes bankrupt, leases the office between 1976 and 1979, and has about $7 million by 1986.

## Exporting

The game reads its `data/*.json` files at run time. When you set up an export preset, add `data/*.json` under **Resources > Filters to export non-resource files** or the exported game won't find them.

## Not in slice 0.2

Staff morale (including people quitting), more than two studios, turning points, the full research tree, franchises and media studios (manga first), your own consoles, art and sound, Steam features and multiplayer. These come in later slices.
