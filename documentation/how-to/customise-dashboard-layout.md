<!--
SPDX-FileCopyrightText: 2025 James Harton

SPDX-License-Identifier: Apache-2.0
-->

# How to Customise the Dashboard's Screens

Declare which screens your robot's dashboard has, and which panels go on
each, in the robot module itself.

## Prerequisites

- Completed [Your First Dashboard](../tutorials/01-your-first-dashboard.md)

## What you can and can't change

Every dashboard has a status strip across the top — the robot's name, the
connection status, the screen tabs, the running commands, the safety pill
and the light/dark toggle — and an **Events** screen at the end. Neither can
be configured, so every Beam Bots dashboard behaves the same way when you
need to disarm it in a hurry.

Everything between them is yours. `mix igniter.install bb_liveview` gives
the robot a `dashboard` section with an Operate and a Tune screen to start
from. A robot without a `dashboard` section gets **Operate** — the 3D view
(and a camera tab, if the robot has cameras) with commands and joints beside
it — and, when the robot has parameters, **Tune**, with the parameter
editor.

## Step 1: Add the extension

The installer has already done this, unless you added `bb_liveview` by hand
or the installer warned that it couldn't.

```elixir
defmodule MyRobot do
  use BB, extensions: [BB.LiveView.Dashboard]

  # ... topology, commands, parameters ...
end
```

If you use `mix format`, add `:bb_liveview` to `import_deps` in
`.formatter.exs` so the DSL formats without parentheses. A panel with no
arguments still needs them, as in `visualisation()`, or Elixir reads it as a
variable.

## Step 2: Declare a split screen

A split screen has a `main` region and a `side` region. A single panel in
`main` fills it; with several, a row of tabs at the top of `main` picks
which one is shown, each labelled with its panel's title. The panels in `side` stack beside it, and
scroll when they don't fit.

```elixir
dashboard do
  screen :operate do
    main do
      visualisation()
      camera :head_camera
    end

    side do
      commands [:home, :stow]
      joints [:shoulder, :elbow]
    end
  end
end
```

Either region can be left out, and the other then takes the full width.

## Step 3: Add another screen

Each `screen` is another tab. Declaring any screen replaces the defaults, so
list every screen you want; they appear in the order you declare them, with
**Events** after them.

```elixir
dashboard do
  screen :operate do
    # ... as above ...
  end

  screen :tune do
    main do
      parameters()
    end
  end
end
```

A screen's tab is labelled with its name in words — `:kitchen_sink` is
"Kitchen sink" — unless you give it a `title`. `:events` is taken by the
Events screen.

## Step 4: Declare a grid screen

A grid screen lays its panels out in `columns` columns, 4 unless you say
otherwise. Each panel takes `span: {columns, rows}` cells, `{1, 1}` by
default.

```elixir
screen :monitor do
  title "Wall"
  layout :grid
  columns 4

  camera :head_camera, span: {2, 2}
  event_stream filter: [:command], span: {2, 1}, title: "Commands"
  parameters [[:motion, :limits]], span: {2, 1}
end
```

Grid panels go straight in the screen; `main` and `side` are only for split
screens.

Panels fill the grid in the order you declare them, left to right and row by
row. One too wide for what's left of a row starts the next row and leaves a
gap. A panel spanning several rows keeps its columns in the rows below, as
the camera does here, so choose spans that fill each row, counting the
columns a taller panel above still holds. Rows grow to fit their tallest
panel and stretch to fill the screen; a screen with more than fits the
window scrolls.

## The panels

| Panel | Argument | Shows |
|---|---|---|
| `visualisation()` | — | The 3D view |
| `camera` | a camera sensor's name, or none for every camera | Live camera preview |
| `commands` | command names, default all | Commands by category, with their arguments, Run and Cancel |
| `joints` | joint names, in the order to show them, default every movable joint | Joint position sliders |
| `parameters` | groups, default all — an atom for a top-level group or bridge, a list for a nested group | The parameter editor |
| `drive` | `publish:` and `stop:` functions, and optionally `rate:`, `throttle_scale:` and `turn_scale:` | Hold-to-drive; see `BB.LiveView.Drive` |
| `event_stream` | `filter:`, the topics to show, each the first part of a path: `:sensor`, `:command`, `:param` or `:state_machine` | Live PubSub messages |
| `panel` | a panel module, or `{module, options}` | A sensor's readings, or your own panel; see below |

Every panel takes `title:`, and on a grid screen `span:`. The
[DSL reference](../dsls/DSL-BB.LiveView.Dashboard.md) has every option. It
lists each panel once for every place it can go, with the same options
each time.

## Step 5: Show a sensor's readings

`panel` takes a panel module and its options. `bb_liveview` has one for
each of `bb`'s standard sensor messages; give it the sensor to watch.

```elixir
screen :monitor do
  layout :grid

  panel {BB.LiveView.Panel.BatteryState, sensor: :battery}, title: "Battery", span: {2, 1}
  panel {BB.LiveView.Panel.PowerState, sensor: :motor_bus}, title: "Motors"
  panel {BB.LiveView.Panel.Imu, sensor: :imu}, title: "IMU"
  panel {BB.LiveView.Panel.Range, sensor: :front_sonar, refresh_rate: ~u(10 hertz)}
end
```

| Module | Message | Shows |
|---|---|---|
| `BB.LiveView.Panel.BatteryState` | `BB.Message.Sensor.BatteryState` | Charge, voltage with a sparkline, current, status and health |
| `BB.LiveView.Panel.PowerState` | `BB.Message.Sensor.PowerState` | Voltage and current with sparklines, and power |
| `BB.LiveView.Panel.Imu` | `BB.Message.Sensor.Imu` | Roll, pitch and yaw, angular velocity and acceleration |
| `BB.LiveView.Panel.Range` | `BB.Message.Sensor.Range` | Distance with a sparkline, or that nothing is in range |

Each takes `sensor`, `refresh_rate` (how often it shows a new reading,
default 5 hertz) and, where it has sparklines, `window` (how many seconds
they show, default 60). Sparklines keep their history in the browser, so
they start from the current reading when the page loads.

Compiling the robot fails if `sensor` names a sensor the robot doesn't have,
or if a panel is given an option it doesn't take.

## Step 6: Add a panel of your own

A panel module is a LiveComponent that does `use BB.LiveView.Panel`. Put it
on a screen like any other panel:

```elixir
panel {MyAppWeb.CellPanel, sensor: :motor_bus, warn_below: 11.1}, title: "Cells"
```

[How to Write Your Own Panel](write-a-custom-panel.md) shows how to write
one.

## Step 7: Drive the robot

`mix igniter.install bb_liveview --drive` puts a `drive` panel beside
Operate's commands, and generates a `MyRobot.Drive` module for it to call.
For a robot that already has a `dashboard` section, add the panel by hand:

```elixir
side do
  drive publish: {MyRobot.Drive, :tick}, stop: {MyRobot.Drive, :stop}
  commands()
end
```

While a direction is held, the panel calls `publish(robot, throttle, turn)`
`rate` times a second (20 unless given), and `stop(robot)` when it is let
go. The browser
asks for each tick, so if it hangs or loses its connection, the ticks stop
and `stop` may never be called. Have `publish` keep the robot moving only
briefly, such as by sending a velocity command with a short duration.

The panel calls `publish` whether or not the robot is armed. Send actuator
commands with the `BB.Actuator` functions, and a disarmed robot refuses
them. A `publish` that moves the robot some other way must check
`BB.Safety.armed?/1` itself. `BB.LiveView.Drive` has an example and the
rest of the options.

## On narrow windows

At 1024 pixels wide or narrower, every screen becomes one column. A split
screen puts `side` under `main`; a grid screen makes every panel full width,
keeping its row span. Check a screen at the width it will be used at, especially a grid
whose spans you've arranged side by side.

## Linking to a screen

Each screen has its own URL: `?screen=monitor` opens the dashboard on the
**monitor** screen. It is matched against the screen's name, not its title,
and an unknown name opens the first screen.

## When the robot doesn't compile

Compiling the robot checks every screen: that it can be laid out as
written, and that each panel names joints, commands, sensors and parameter
groups the robot has. The error names the screen. Only the first problem is
reported, so fix it and compile again.
[Dashboard Screens and Layout](../reference/dashboard-screens.md#compile-errors)
lists every check.
