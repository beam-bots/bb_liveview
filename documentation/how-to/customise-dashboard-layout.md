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

Everything between them is yours. `mix igniter.install bb_liveview` gives
the robot a `dashboard` section with an Operate and a Tune screen to start
from. A robot without one gets two screens:

- **Operate** — the 3D view (and a camera tab, if the robot has cameras) with
  commands and joints beside it.
- **Tune** — the parameter editor, when the robot has parameters.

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
| `drive` | `publish:` and `stop:` functions, and optionally `rate:`, `throttle_scale:` and `turn_scale:` | Hold-to-drive; see `BB.LiveView.Drive` |
| `event_stream` | `filter:` path prefixes | Live PubSub messages |
| `panel` | a panel module, or `{module, options}` | A sensor's readings, or your own panel; see below |

Every panel takes `title:` and `span:`.

Compiling the robot fails if a panel names a joint, command, sensor or
parameter group the robot doesn't have, with the screen it is on.

## Step 4: Show a sensor's readings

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
they start empty when the page loads.

Compiling the robot fails if `sensor` names a sensor the robot doesn't have,
or if a panel is given an option it doesn't take.

## Step 5: Write your own panel

A panel is a LiveComponent that does `use BB.LiveView.Panel`. It's given
`id`, `title`, `robot_module` and its options as assigns, and draws itself
in the `panel/1` frame that the built-in panels use. Name a `sensor` (or a
`path`) and `@message` holds the newest message published there.

```elixir
defmodule MyAppWeb.CellPanel do
  use BB.LiveView.Panel

  @impl BB.LiveView.Panel
  def options_schema do
    BB.LiveView.Panel.sensor_options() ++
      [warn_below: [type: :float, required: true, doc: "The voltage to warn below."]]
  end

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div>
      <.panel title={@title} message={@message}>
        <:cell :let={power} label="Voltage">
          <.value value={Localize.Unit.new!(power.voltage, "volt")} fractional_digits={2} />
          <.sparkline id={"#{@id}-voltage"} value={power.voltage} sample={@message.monotonic_time} />
        </:cell>
        <:cell :let={power} label="Status">
          <.badge :if={power.voltage < @warn_below} variant="danger">Low</.badge>
          <.badge :if={power.voltage >= @warn_below} variant="success">OK</.badge>
        </:cell>
      </.panel>
    </div>
    """
  end
end
```

```elixir
panel {MyAppWeb.CellPanel, sensor: :motor_bus, warn_below: 11.1}, title: "Cells"
```

The `<div>` is there because a LiveComponent's root has to be a plain HTML
tag. Until the first message arrives the frame says it is waiting, so the
cells never see `nil`.

A panel that defines its own `update/2` must hand everything it doesn't
handle itself to `BB.LiveView.Panel.update/3`, including the
`%{event: {:messages, messages}}` updates that carry its messages:

```elixir
@impl Phoenix.LiveComponent
def update(%{event: :reset_peak}, socket), do: {:ok, assign(socket, :peak, nil)}
def update(assigns, socket), do: BB.LiveView.Panel.update(__MODULE__, assigns, socket)
```

`BB.LiveView.Panel` has the rest: watching other topics with `topics/1`,
and the building blocks `use BB.LiveView.Panel` imports.

The dashboard only renders the screen on view — and on a split screen only
the main panel whose tab is selected — so a panel is mounted afresh each time
it comes into view, with no history of what it missed.

## Linking to a screen

Each screen has its own URL: `?screen=monitor` opens the dashboard on the
**monitor** screen.
