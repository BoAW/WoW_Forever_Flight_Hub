# Flight Hub

A World of Warcraft addon for flight paths: it shows them on the zone maps and finds the way along the roads to the nearest ones.

Draw the roads on the zone maps once, and Flight Hub draws the way from where you stand to the three nearest flight masters you can fly from, each in its own colour with its name and the distance in yards. Click a flight path to follow the way to it with an arrow. Point at any flight path on the map to see how far it is along the roads.

## Features

- **Flight paths on the zone maps** - the flight paths you know, and if you like the ones you have not found yet, on the zone maps where the game itself does not show them.
- **Factions** - show the Alliance flight paths, the Horde flight paths, those for both, or any mix of them.
- **Draw the roads** - click along the roads on a zone map to draw them. Drag a point to move it, click a line to add a point in it, and right-click a point or a line to delete it. Hold down Shift and drag the map to move around a zoomed-in map while you draw.
- **Record a road where you walk** - click **Record** (the red circle) in the road drawing box on the map, or type `/flighthub road record`, and a road is drawn where your character walks, also where the map shows no road. Points are added only where the way bends, so a straight stretch is a single line. When you come within 15 yards of a road already drawn, the new road is joined to it, and no points are added while you walk along it. Nothing is recorded while you fly, are dead or are in a dungeon, and a portal or a hearthstone starts a new road. Turn it off before you take a boat or a zeppelin, or the way across the water is recorded too.
- **The way to the nearest flight paths** - lines along the roads from you to the three nearest flight masters of your own faction or of no faction, known or not yet found, in blue, green and orange, each with its name and the distance. They are shown on every zone map of the continent you are on and follow you as you move.
- **Follow the way with an arrow** - click a flight path on a zone map to follow the way to it. An arrow under the minimap points along the roads to where you should go next, with the name and the distance. The way you follow is drawn thicker on the map, in purple when it is not one of the three nearest. The arrow goes away when you get there or take a flight. Hold down Shift and drag the arrow to move it. Right-click it for its menu: lock it, choose the size of the arrow and its text and the background colour, or stop following. Clicking the flight path again also stops following, and so does turning Ways to nearest flight paths off.
- **The way on the minimap** - the way you follow is also drawn as a line on the minimap. It turns with the minimap when Rotate Minimap is on. The arrow and the line on the minimap can each be turned on and off.
- **Distance to any flight path** - point at a flight path on the map to see how far it is from you along the roads.
- **Menu on the world map** - a button in the top right corner of the world map opens a menu with all the choices. Hold down Shift and drag it to move it.
- **Quick checkbox on the map** - a Nearest flight paths checkbox in the bottom left corner of the map turns the ways to the nearest flight paths on and off. Hold down Shift and drag it to move it, anywhere on the screen, also beside the map. The road drawing box is moved the same way.
- **Buttons with icons** - the road drawing box has small buttons with icons: a tick for End road, an arrow back for Undo, a square for Stop drawing, which stops both drawing and recording, and a red circle for Record, which becomes a square while a road is recorded. Hold the mouse over a button to see its name.
- **Fold the boxes up** - the button in the top right corner of the box of checkboxes and of the road drawing box folds the box up to a narrow title line, so it is not in the way of drawing, and out again.
- **Options pages** - the Flight Hub page in the game's options has a description, About and the changelog, and a page under it for each part: Zone maps, Following a flight path and Factions. Each option is explained under it.

## Installation

1. Download the latest release zip.
2. Unpack it into the game's `Interface\AddOns` folder, so the addon ends up in `Interface\AddOns\flight_hub`.
3. Start the game.

## How to use

1. Open the world map and go to a zone. The flight paths are shown there.
2. Type `/flighthub road draw` to start drawing roads. Click along a road on the zone map; each click adds a point and a line from the point before. Click **End road** (the tick) in the box on the map to start a new road, and type `/flighthub road draw` again to stop drawing.
3. Or click **Record** in the box on the map, or type `/flighthub road record`, and walk the way: the road is drawn where you go. Click **Stop recording**, or type the command again, to stop. The points can be moved and deleted afterwards like the ones you click.
4. To join a road in one zone to the same road in the next, put a point at the edge of the zone, go to the next zone, and click the same place there.
5. Tick **Ways to nearest flight paths** in the menu of the button on the map.
6. Point at a flight path to see its distance along the roads.
7. Click a flight path to follow the way to it with the arrow.

The roads are saved when you type `/reload` or log out.

## Commands

| Command | What it does |
| --- | --- |
| `/flighthub` | Opens the Flight Hub page in the options. |
| `/flighthub road draw` | Turns drawing roads on the zone maps on and off. |
| `/flighthub road record` | Turns recording a road where you walk on and off. |

## With Mini Tweaker or Pet Map

Flight Hub works on its own. With Mini Tweaker or Pet Map installed as well, the three addons share one button on the world map, with a submenu for each of them.

## Files

| File | What it does |
| --- | --- |
| `flight_hub.toc` | The addon's name, version and the files it loads. |
| `locales/` | The texts in each language. `enUS.lua` holds the English texts in groups, such as `L.Options.ShowMinimapButton`; the file for the game's language replaces the ones it translates, and a text without a translation is shown in English. |
| `map_button.lua` | The button on the world map, shared with Mini Tweaker and Pet Map. |
| `map_toggles.lua` | The box with the Nearest flight paths checkbox on the world map, shared with Mini Tweaker. |
| `core.lua` | Small helpers for the world map. |
| `flight_paths.lua` | The flight paths on the zone maps. |
| `road_drawing.lua` | Drawing and changing the roads on the zone maps. |
| `road_route.lua` | The ways along the roads to the nearest flight paths, the way to a flight path you follow, and the distance to a flight path you point at. |
| `arrow.lua` | The arrow that points along the roads to the flight path you follow. |
| `minimap_route.lua` | The way to the flight path you follow as a line on the minimap. |
| `options.lua` | The options page, the menu of the button on the world map and the `/flighthub` command. |
| `templates.xml` | The flight path on the zone maps and a line of text on the options page. |

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
