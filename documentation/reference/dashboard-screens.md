<!--
SPDX-FileCopyrightText: 2026 James Harton

SPDX-License-Identifier: Apache-2.0
-->

# Dashboard Screens and Layout

How the dashboard lays out the screens a robot declares in its `dashboard`
section. The options themselves are in the
[DSL reference](../dsls/DSL-BB.LiveView.Dashboard.md); to change a robot's
screens, see
[How to Customise the Dashboard's Screens](../how-to/customise-dashboard-layout.md).

## The page

Every dashboard has a status strip across the top: the robot's name, the
connection status, a tab for each screen, the alarm count (while Alarmist
is running), the running commands, the safety pill and the light/dark
toggle. Below it is the screen whose tab is selected.
Only that screen is rendered; leaving it removes its panels, and coming back
usually mounts them again, with no history of what they missed.

| Screen | When |
|---|---|
| The robot's declared screens, in the order they are declared | When the robot has a `dashboard` section |
| **Operate**, then **Tune** | When it doesn't (see [Default screens](#default-screens)) |
| **Alarms** | While Alarmist is running (see [The Alarms screen](#the-alarms-screen)) |
| **Events** | Always, last |

The first screen is shown first. `?screen=<name>` opens another, matched
exactly against the screen's name (`?screen=kitchen_sink`, not its title);
an unknown name opens the first screen.

## Screens

| Option | Default | |
|---|---|---|
| `name` | required | Unique among the robot's screens. `:alarms` and `:events` are taken. |
| `title` | the name in words | The tab's label. `:kitchen_sink` is "Kitchen sink"; the rest of the name is lowercased, so `:ros_bridge` is "Ros bridge". |
| `layout` | `:split` | `:split` or `:grid`. |
| `columns` | 4 | `:grid` screens only. |

## Split screens

A split screen has a `main` region, a `side` region, or both.

- `main` takes the width `side` leaves. With one panel, the panel fills it.
  With more, a row of tabs at the top of `main` picks which one is shown,
  each labelled with its panel's title, in the order they are declared. The
  first is selected. The selection is kept per screen while the page is
  open, but isn't part of the URL. Only the selected panel is rendered,
  apart from a `camera` panel, which stays in the page, hidden, so that it
  can stop its previews.
- `side` takes 30% of the width, and is never narrower than 340 pixels.
  Its panels stack in the order they are declared, each as tall as its
  content, and the region scrolls when they don't fit.
- A screen with only one of the two gives it the full width.

## Grid screens

A grid screen has `columns` equal columns and as many rows as its panels
need. Each panel takes `span: {columns, rows}` cells, `{1, 1}` by default.

- Panels are placed in the order they are declared, left to right and row by
  row. A panel too wide for what is left of a row starts the next one,
  leaving a gap; later panels don't go back to fill it.
- A panel spanning several rows keeps its columns in the rows below it, and
  the panels in those rows fill the columns it leaves.
- A panel is never shorter than its content or 260 pixels; a panel spanning
  several rows shares that height across them. Rows stretch to fill the
  screen when there is room, and when the panels are taller than the window,
  the screen scrolls.
- A panel's span can't be wider than the screen's `columns`.

## Narrow windows

At 1024 pixels wide or narrower:

- a split screen becomes one column, with `side` under `main`, and `main` is
  at least 60% of the window's height;
- a grid screen becomes one column: every panel is full width, and keeps
  its row span.

The status strip wraps onto more lines, but the screen tabs stay on one, so
a dashboard with many screens can run off the edge of a narrow window. The
parameter editor, the event stream and sensor readings rearrange themselves
to the width they are given, wherever they are placed.

## The Alarms screen

A one-column grid listing the node's active alarms: the robot's own first,
under "This robot", then the rest of the node's, each group most severe
first and then longest set. An alarm is the robot's own when its id is a
module beneath the robot's module, or a tuple starting with one. Each shows
its level, its name and arguments, its description, and how long it has
been set, which is unknown for an alarm set before the page opened.

It is there only while [Alarmist](https://hex.pm/packages/alarmist), an
optional dependency, is running, and so is the alarm count in the status
strip, which links to it. Like the Events screen, it can't be changed,
removed or replaced. It shows alarms; it has no way to clear them, since
an alarm is cleared by whatever set it.

## The Events screen

A one-column grid holding a single, unfiltered `event_stream` that fills the
screen. It can't be changed, removed or replaced; a robot that wants a
filtered event stream declares one on a screen of its own.

## Default screens

A robot without a `dashboard` section gets:

- **Operate**, a split screen: the 3D view in `main`, with a camera tab when
  the robot has cameras, and commands and joints in `side`.
- **Tune**, a split screen with the parameter editor in `main`, when the
  robot has parameters.

Whether there are cameras and parameters is decided when the page connects,
from the running robot: parameters its components register count. There is
no drive panel, because driving needs functions only the robot can name.

A robot with a `dashboard` section gets exactly the screens it declares. A
`camera` or `parameters` panel on a robot without cameras or parameters says
so in its frame.

## Panel titles

A panel's title is its heading and, in `main`, its tab's label. Unless
given `title:`, it is:

| Panel | Title |
|---|---|
| `camera` | "Camera"; with a camera named, the name in words (`:head_camera` is "Head camera") |
| `commands` | "Commands" |
| `drive` | "Drive" |
| `event_stream` | "Events" |
| `joints` | "Joints" |
| `panel` | the last part of the module's name (`MyAppWeb.WeatherPanel` is "WeatherPanel") |
| `parameters` | "Parameters" |
| `visualisation` | "3D view" |

## Panel ids

Each panel on a screen has the id `<screen>-<type>`: `operate-joints`,
`monitor-camera`. A second panel of the same type on the screen gets `-2`,
a third `-3`, counting `main` before `side`. Every `panel` has the type
`custom`, so two panel modules on `:monitor` are `monitor-custom` and
`monitor-custom-2`. A panel module receives its id as `@id`.

These attributes are stable, for tests and for finding things in the page:

| Selector | Matches |
|---|---|
| `[data-role=screen-tab][data-screen=<name>]` | A screen's tab; the selected one has `aria-current=page` |
| `[data-role=screen][data-screen=<name>]` | The screen being shown |
| `[data-role=view-tab][data-panel=<id>]` | A tab in `main`; the selected one has `aria-selected=true` |
| `[data-role=panel][data-panel=<id>]` | A panel |

## Compile errors

Compiling the robot checks every screen. Only the first problem is
reported, as a `Spark.Error.DslError`. The dashboard's own checks name the
screen, and point at the screen or the panel the problem is in. Spark's
checks (two `main`s or `side`s, and a missing or mistyped option) give
Spark's own path and message.

| Problem | Message |
|---|---|
| Two screens with one name | there is already a screen named `:name` |
| A screen called `:alarms` or `:events` | `:alarms` (or `:events`) is reserved for one of the dashboard's own screens |
| `main` or `side` on a grid | a `:grid` screen holds panels directly, not `main` or `side` |
| A grid with no panels | a `:grid` screen needs at least one panel |
| A span wider than the grid | `span` is 5 columns wide, but the screen has 4 |
| Panels directly in a split screen | a `:split` screen puts its panels in `main` and `side`; use `layout: :grid` to place them directly |
| A split screen with neither region | a `:split` screen needs a `main` or a `side` region |
| `columns` on a split screen | `columns` only applies to a `:grid` screen |
| An empty region | `main` needs at least one panel (or `side`) |
| `span` on a panel in a region | `span` only applies to panels on a `:grid` screen |
| Two `main`s or two `side`s | Expected a single main, got 2 |
| A joint that doesn't exist, or that isn't revolute, continuous or prismatic | the robot has no movable joint named `:name` |
| A command that doesn't exist | the robot has no command named `:name` |
| A camera, or a panel module's `sensor`, that isn't one of the robot's sensors | the robot has no sensor named `:name` |
| A parameter group or bridge that isn't in the robot's `parameters` section | no parameter group or bridge at `:name` (or the path) |
| A panel module option the dashboard sets | the dashboard gives every panel `id`, so it can't be a panel module's option |
| `title` among a panel module's options | the dashboard sets a panel's `title`; write `panel {Module, options}, title: "..."` instead |
| A panel module option its `options_schema/0` doesn't allow | the module's name and Spark's message, such as unknown options [:colour] |
| A missing or mistyped option | Spark's message, such as required :stop option not found |

A panel module's options are checked against its `options_schema/0` when
the robot compiles only if the module can be loaded by then. One in the
same application, in a file of its own, can: the robot waits for it to
compile, and compiles again when it changes. One from an application
compiled after the robot, or defined later in the robot's own file, can't.
Its `sensor` and the reserved names are still checked, but its schema is
checked only when the panel is shown, and a panel whose module can't be
loaded, or whose options don't suit it, shows what is wrong in its frame
while the rest of the screen works.
