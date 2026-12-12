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
screen tabs, the running commands and the safety pill — and an **Events**
screen at the end. Neither can be configured, so every Beam Bots dashboard
behaves the same way when you need to disarm it in a hurry.

Everything between them is yours. A robot without a `dashboard` section gets
two screens:

- **Operate** — the 3D view (and a camera tab, if the robot has cameras) with
  drive, commands and joints beside it.
- **Tune** — the parameter editor, when the robot has parameters.

## Step 1: Add the extension

```elixir
defmodule MyRobot do
  use BB, extensions: [BB.LiveView.Dashboard]

  # ... topology, commands, parameters ...
end
```

If you use `mix format`, add `:bb_liveview` to `import_deps` in
`.formatter.exs` so the DSL formats without parentheses.

## Step 2: Declare a split screen

A split screen has a `main` region and a `side` region. The panels in `main`
share one large view, with a tab for each; the panels in `side` stack beside
it.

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

Declaring any screen replaces the defaults, so list every screen you want.
The screens appear in the order you declare them, with **Events** after them.

## Step 3: Declare a grid screen

A grid screen lays its panels out in `columns` columns. Each panel takes
`span: {columns, rows}` cells, `{1, 1}` by default.

```elixir
screen :monitor do
  title "Wall"
  layout :grid
  columns 4

  camera :head_camera, span: {2, 2}
  event_stream filter: [:command], title: "Commands"
  parameters [[:motion, :limits]]
end
```

Grid panels go straight in the screen; `main` and `side` are only for split
screens.

## The panels

| Panel | Argument | Shows |
|---|---|---|
| `visualisation()` | — | The 3D view |
| `camera` | a camera sensor's name, or none for every camera | Live camera preview |
| `commands` | command names, default all | Commands with their arguments, Run and Cancel |
| `joints` | joint names, default every movable joint | Joint position sliders |
| `parameters` | groups, default all — an atom for a top-level group or bridge, a list for a nested group | The parameter editor |
| `drive()` | — | Hold-to-drive; needs the `:drive` option on `bb_dashboard` |
| `event_stream` | `filter:` path prefixes | Live PubSub messages |
| `panel` | a LiveComponent module | Your own panel, see below |

Every panel takes `title:` and `span:`.

Compiling the robot fails if a panel names a joint, command, sensor or
parameter group the robot doesn't have, with the screen it is on.

## Step 4: Add your own panel

`panel` puts any LiveComponent on a screen. The dashboard draws the panel's
frame and heading, and renders your component inside it with `id`,
`robot_module` and whatever you put in `options:`.

```elixir
screen :monitor do
  layout :grid

  panel MyAppWeb.BatteryPanel, title: "Battery", options: [warn_below: 11.1]
end
```

```elixir
defmodule MyAppWeb.BatteryPanel do
  use Phoenix.LiveComponent

  def render(assigns) do
    ~H"""
    <p>Warn below {@warn_below} V</p>
    """
  end
end
```

The dashboard only renders the screen on view — and on a split screen only
the main panel whose tab is selected — so a panel is mounted afresh each time
it comes into view. Read the state you need in `update/2` rather than
expecting the component to have been listening all along.

## Linking to a screen

Each screen has its own URL: `?screen=monitor` opens the dashboard on the
**monitor** screen.
