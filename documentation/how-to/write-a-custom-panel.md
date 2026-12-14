<!--
SPDX-FileCopyrightText: 2026 James Harton

SPDX-License-Identifier: Apache-2.0
-->

# How to Write Your Own Panel

Show something the built-in panels don't, in the same frame and style, on
any screen of your robot's dashboard.

## Prerequisites

- A robot with a `dashboard` section (see
  [How to Customise the Dashboard's Screens](customise-dashboard-layout.md))
- Familiarity with `Phoenix.LiveComponent` and HEEx

## Step 1: Write the module

A panel is a `Phoenix.LiveComponent` that does `use BB.LiveView.Panel`, and
draws itself in `<.panel>`, the frame every dashboard panel uses:

```elixir
defmodule MyAppWeb.HelloPanel do
  use BB.LiveView.Panel

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div>
      <.panel title={@title}>
        <p>Hello from {inspect(@robot_module)}.</p>
      </.panel>
    </div>
    """
  end
end
```

The `<div>` is there because a LiveComponent's root has to be a plain HTML
tag, not a component. The dashboard takes it out of the layout, so it
doesn't change how the panel looks.

Every panel is given `@id`, `@title` and `@robot_module`, along with
`@myself` as any LiveComponent is. `use BB.LiveView.Panel` imports the
components in `BB.LiveView.Components`, so `<.panel>`, `<.value>`,
`<.button>` and the rest need no prefix.

## Step 2: Put it on a screen

Name the module with `panel`, in a region of a split screen or on a grid:

```elixir
dashboard do
  screen :operate do
    main do
      visualisation()
    end

    side do
      panel MyAppWeb.HelloPanel, title: "Hello"
      commands()
    end
  end
end
```

Without `title:` the panel is titled with the last part of its module's
name, `HelloPanel` here.

## Step 3: Show a sensor's readings

Give the panel the options of a panel that shows a sensor, and the newest
message that sensor publishes is `@message`:

```elixir
defmodule MyAppWeb.CellPanel do
  use BB.LiveView.Panel

  @impl BB.LiveView.Panel
  def options_schema, do: BB.LiveView.Panel.sensor_options()

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div>
      <.panel title={@title} message={@message}>
        <:cell :let={power} label="Voltage">
          <.value value={Localize.Unit.new!(power.voltage, "volt")} fractional_digits={2} />
          <.sparkline id={"#{@id}-voltage"} value={power.voltage} sample={@message.monotonic_time} />
        </:cell>
      </.panel>
    </div>
    """
  end
end
```

```elixir
panel {MyAppWeb.CellPanel, sensor: :motor_bus}, title: "Cells"
```

`sensor_options/0` gives the panel two options: `sensor`, the sensor to
watch, and `refresh_rate`, how often at most to show a new message (5 hertz
unless given, such as `refresh_rate: ~u(2 hertz)`).

Handed `message`, `<.panel>` says it is waiting until the first message
arrives, then gives each cell the message's payload (here a
`BB.Message.Sensor.PowerState`). The cells never see `nil`, so they don't
need to check. Cells sit side by side, and wrap when the panel is narrow.

`<.value>` shows a reading as a large number with its unit, in the
dashboard's locale. `<.sparkline>` draws its recent history: the browser
keeps it, adding a point each time `sample` changes, so when the page loads
it holds only the current reading. It shows 60 seconds unless given
`window`. To let the robot choose, add `BB.LiveView.Panel.window_option()`
to the schema and pass it on as `window={@window}`.

## Step 4: Add options of your own

Add to the schema, and each option becomes an assign:

```elixir
@impl BB.LiveView.Panel
def options_schema do
  BB.LiveView.Panel.sensor_options() ++
    [warn_below: [type: :float, required: true, doc: "The voltage to warn below."]]
end
```

```heex
<:cell :let={power} label="Status">
  <.badge :if={power.voltage < @warn_below} variant="danger">Low</.badge>
  <.badge :if={power.voltage >= @warn_below} variant="success">OK</.badge>
</:cell>
```

```elixir
panel {MyAppWeb.CellPanel, sensor: :motor_bus, warn_below: 11.1}, title: "Cells"
```

The schema is a `Spark.Options` schema, and the options are checked against
it: a missing `warn_below`, a `warn_below` that isn't a float, or an option
the schema doesn't name is an error, and so is a `sensor` the robot doesn't
have. See [When the options are checked](#when-the-options-are-checked).

A few names can't be options, because the dashboard gives every panel an
assign by that name: `event`, `id`, `message`, `messages`, `module`,
`myself` and `robot_module`. Nor can `title`, which is written outside the
tuple, as above.

## Step 5: Keep state, and respond to clicks

A panel is an ordinary LiveComponent, so it keeps state in its assigns and
handles events sent to `@myself`. This one remembers the highest voltage it
has seen, until it is reset:

```elixir
@impl Phoenix.LiveComponent
def mount(socket), do: {:ok, assign(socket, :peak, nil)}

@impl Phoenix.LiveComponent
def update(%{event: {:messages, _messages}} = assigns, socket) do
  {:ok, socket} = BB.LiveView.Panel.update(__MODULE__, assigns, socket)
  voltage = socket.assigns.message.payload.voltage

  {:ok, update(socket, :peak, &max(&1 || voltage, voltage))}
end

def update(assigns, socket), do: BB.LiveView.Panel.update(__MODULE__, assigns, socket)

@impl Phoenix.LiveComponent
def handle_event("reset", _params, socket), do: {:noreply, assign(socket, :peak, nil)}
```

```heex
<.panel title={@title} message={@message}>
  <:action>
    <.button phx-click="reset" phx-target={@myself}>Reset peak</.button>
  </:action>
  <:cell label="Peak">
    <.value value={@peak && Localize.Unit.new!(@peak, "volt")} fractional_digits={2} />
  </:cell>
</.panel>
```

Messages reach a panel as an update carrying `event: {:messages,
messages}`. `use BB.LiveView.Panel` defines an `update/2` that handles them,
and a panel that defines its own must hand them, and every other update it
doesn't handle itself, to `BB.LiveView.Panel.update/3`. That is what sets
`@message` and the panel's options, and tells the dashboard what the panel
watches.

Actions go in the frame's header, at its right. `<.value>` shows `nil` as a
dash.

Don't count on the state outliving the panel's time on screen, or on its
being reset. Switching to another screen, or to another tab in `main`,
removes the panel, and coming back usually mounts it again, so `@peak`
starts from `nil`. But LiveView can bring back a panel it hasn't finished
removing with the assigns it had. Either way, the panel sees only messages
published after it came back.

## Step 6: Watch a topic that isn't a sensor's

Give the panel a `path` option, and it watches that path instead:

```elixir
@impl BB.LiveView.Panel
def options_schema do
  [
    path: [type: {:list, :atom}, required: true, doc: "The path to watch."],
    refresh_rate: BB.LiveView.Panel.refresh_rate_option()
  ]
end
```

```elixir
panel {MyAppWeb.StatePanel, path: [:state_machine]}, title: "State"
```

Unlike `sensor`, `path` isn't checked against the robot when it compiles.

## Step 7: Watch more than one topic

To watch more than one topic, define `topics/1`. It is given the panel's
assigns and returns the paths to watch. `@messages` holds the newest
message on each path the panel has been handed, keyed by that path, so a
topic that is a prefix can give several:

```elixir
defmodule MyAppWeb.BusesPanel do
  use BB.LiveView.Panel

  @impl BB.LiveView.Panel
  def options_schema do
    [
      sensors: [type: {:list, :atom}, required: true, doc: "The power sensors to show."],
      refresh_rate: BB.LiveView.Panel.refresh_rate_option()
    ]
  end

  @impl BB.LiveView.Panel
  def topics(assigns) do
    Enum.map(assigns.sensors, &BB.LiveView.Panel.sensor_topic(assigns.robot_module, &1))
  end

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div>
      <.panel title={@title}>
        <.empty_state :if={@messages == %{}} message="No readings yet" />
        <:cell :for={{path, message} <- Enum.sort(@messages)} label={inspect(List.last(path))}>
          <.value value={Localize.Unit.new!(message.payload.voltage, "volt")} fractional_digits={2} />
        </:cell>
      </.panel>
    </div>
    """
  end
end
```

`BB.LiveView.Panel.sensor_topic/2` turns a sensor's name into the path it
publishes on. A topic matches every path that starts with it, so
`[:sensor]` alone would watch every sensor the robot has.

Only messages beneath `[:sensor]`, `[:param]`, `[:command]` and
`[:state_machine]` reach a panel, because those are what the dashboard
subscribes to. Don't call `BB.subscribe/2` from a panel: it runs in the
dashboard's process, so the subscription would be the dashboard's.

Unlike `sensor`, the names in a list option aren't checked against the
robot's sensors when the robot compiles.

## Step 8: Do slow work without stopping the dashboard

Every panel runs in the dashboard's LiveView process, alongside the status
strip and its safety pill. A `handle_event/3` that waits on something slow
holds all of them up until it returns. Use `Phoenix.LiveView.start_async/3`
instead, and handle the result in `handle_async/3`:

```elixir
@impl Phoenix.LiveComponent
def mount(socket), do: {:ok, assign(socket, calibrating?: false, error: nil)}

@impl Phoenix.LiveComponent
def handle_event("calibrate", _params, socket) do
  robot = socket.assigns.robot_module

  {:noreply,
   socket
   |> assign(:calibrating?, true)
   |> start_async(:calibrate, fn -> MyApp.Calibration.run(robot) end)}
end

@impl Phoenix.LiveComponent
def handle_async(:calibrate, {:ok, _result}, socket),
  do: {:noreply, assign(socket, :calibrating?, false)}

def handle_async(:calibrate, {:exit, reason}, socket) do
  {:noreply, assign(socket, calibrating?: false, error: "Calibration failed: #{inspect(reason)}")}
end
```

```heex
<:action>
  <.spinner :if={@calibrating?} />
  <.button phx-click="calibrate" phx-target={@myself} disabled={@calibrating?}>
    Calibrate
  </.button>
</:action>
<.error_message :if={@error} message={@error} />
```

Read anything the function needs from the socket before `start_async/3`,
as `robot` is here, so that the function doesn't copy the whole socket
into the task.

## Style it

The dashboard's page has no place for a stylesheet or JavaScript of your
own. Build a panel from the components in `BB.LiveView.Components` and the
dashboard's `bb-` classes, which follow its light and dark themes, and use
its `var(--bb-*)` colours in a `style` attribute for anything else:

```heex
<span class="bb-mono" style="color: var(--bb-warn)">{@status}</span>
```

[Panel Components](../reference/panel-components.md) lists the components,
the classes and the colours.

## When the options are checked

A panel module in the same application as the robot, in a file of its own,
is checked when the robot compiles: the robot waits for the panel to
compile, and fails with a `Spark.Error.DslError` pointing at the panel:

```text
** (Spark.Error.DslError) [MyApp.Robot]
dashboard -> screen -> power defined in lib/my_app/robot.ex:10::
  MyAppWeb.CellPanel: invalid value for :warn_below option: expected float, got: "x"
```

The robot compiles again whenever the panel does, so changing the panel's
schema checks the robot's options against it.

A panel module the robot can't load while it compiles can't be checked then:
one in an application compiled after the robot's, such as the web
application of an umbrella, or one defined later in the robot's own file.
Its `sensor`, and the names the dashboard reserves, are still checked, but
its schema isn't until the panel is shown. A panel whose options don't suit
its schema, or whose module can't be loaded, then shows what is wrong in its
frame, and the rest of the screen works.

A panel module with no `options_schema/0` takes any options. Only its
`sensor` and the names the dashboard reserves are checked.

## See also

- [Panel Components](../reference/panel-components.md): every component's
  attributes and slots, the assigns a panel is given, and the classes and
  colours
- [How Panels Get Their Messages](../topics/how-panels-get-their-messages.md)
- `BB.LiveView.Panel`, for `watch/3` and the option helpers
- The built-in panels, such as `BB.LiveView.Panel.BatteryState`, are
  written this way, and their source is a fuller example
