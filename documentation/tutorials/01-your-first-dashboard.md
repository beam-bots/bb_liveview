<!--
SPDX-FileCopyrightText: 2025 James Harton

SPDX-License-Identifier: Apache-2.0
-->

# Your First Dashboard

In this tutorial, you'll add a real-time control dashboard to a Phoenix application with a Beam Bots robot.

## What We're Building

A browser-based dashboard that provides:
- Safety controls (arm/disarm)
- Joint position sliders
- 3D robot visualisation
- Real-time event stream
- Command execution forms
- Parameter editor

## Prerequisites

- A Phoenix application
- A BB robot module (see [First Robot](https://hexdocs.pm/bb/01-first-robot.html))
- The `igniter_new` archive: `mix archive.install hex igniter_new`

## Step 1: Install the Dashboard

From your Phoenix application's directory, run:

```bash
mix igniter.install bb_liveview --path /robot
```

The installer:

- adds `bb_liveview` to your dependencies and its formatter rules to
  `.formatter.exs`
- gives your robot a `dashboard` section declaring its screens, which you
  can change later, and adds `BB.LiveView.Dashboard` to its
  `use BB, extensions: [...]` so the section compiles
- mounts the dashboard in your router at `/robot`, in a scope that uses the
  `:browser` pipeline
- adds a `Plug.Static` to your endpoint that serves the dashboard's
  JavaScript and CSS from `/__bb_assets__/`

Your router now contains:

```elixir
scope "/" do
  pipe_through [:browser]
  import BB.LiveView.Router
  bb_dashboard "/robot", robot: MyApp.Robot
end
```

The dashboard shows `MyApp.Robot`, where `MyApp` is your application's
module prefix. If your robot has another name, pass it with `--robot`:

```bash
mix igniter.install bb_liveview --path /robot --robot MyApp.Arm
```

Without `--path`, the dashboard is mounted at `/`.

Add `--drive` to put a `drive` panel beside Operate's commands and generate
`MyApp.Robot.Drive`. Its `tick/3` and `stop/1` do nothing until you fill
them in; see `BB.LiveView.Drive`.

[How the dashboard's assets are served](how-dashboard-assets-are-served.html)
explains why the assets are served from the endpoint rather than the router.

### Starting from nothing

If you don't have a Phoenix application yet, create one with a robot and the
dashboard in one command:

```bash
mix igniter.new my_app --install bb,bb_liveview --auto-phoenix --yes
cd my_app
```

`--auto-phoenix` sets up a minimal Phoenix application and mounts the
dashboard at `/`, so visit `http://localhost:4000/` instead of `/robot` in
Step 3.

### Without Igniter

The README's [Quick Start](readme.html#quick-start) mounts the dashboard by
hand. Without a `dashboard` section your robot gets the default screens; to
declare your own, see
[Customise the Dashboard's Screens](../how-to/customise-dashboard-layout.md).

## Step 2: Start the Robot

The robot must run alongside your endpoint. If you created it with
`mix igniter.install bb`, it already starts with your application:

```elixir
# lib/my_app/application.ex
children = [
  # ...
  MyAppWeb.Endpoint,
  {MyApp.Robot, robot_opts()}
]
```

`robot_opts/0` starts the robot in kinematic simulation when the `SIMULATE`
environment variable is set. Otherwise it reads its options from your
application's config.

If you wrote the robot yourself, add `{MyApp.Robot, simulation: :kinematic}`
to your application's children.

## Step 3: View the Dashboard

Start your Phoenix server with the robot in simulation:

```bash
SIMULATE=1 mix phx.server
```

Navigate to `http://localhost:4000/robot` in your browser.

Across the top is the status strip: the robot's name, a tab for each
screen, the commands running now, the safety pill and a light/dark toggle.
It is on every screen, so arming and disarming are always one click away.

Below it are the screens:

- **Operate** - the 3D view and a **Camera** tab beside the commands and the
  joint sliders. The Camera tab says what to install until your robot has a
  camera; see [Preview cameras on the dashboard](../how-to/preview-cameras.md).
- **Tune** - the parameter editor
- **Events** - the messages the robot publishes on its state machine,
  sensor, parameter and command topics

Operate and Tune come from the `dashboard` section the installer added to
your robot, which now uses the `BB.LiveView.Dashboard` extension:

```elixir
use BB, extensions: [BB.LiveView.Dashboard]

dashboard do
  screen :operate do
    main do
      visualisation()
      camera()
    end

    side do
      commands()
      joints()
    end
  end

  screen :tune do
    main do
      parameters()
    end
  end
end
```

[Customise the Dashboard's Screens](../how-to/customise-dashboard-layout.md) shows
how to change them.

## Step 4: Interact with the Robot

### Arm the Robot

Click **Arm** in the safety pill. It changes from "Disarmed" to "Armed".

### Move Joints

With the robot armed, drag the joint sliders. The 3D view updates as you
drag. Open the **Events** screen afterwards to see the `JointState` messages
the joints published.

### Execute Commands

If your robot defines commands (like `move_to`), each has a row in the
Commands panel saying whether it can run now. Click **Run**; a command that
takes arguments opens a form first. A running command shows how long it has
been running and a **Cancel** button, and appears in the status strip. The
last result appears at the bottom of the panel.

### Monitor Events

Open the **Events** screen. **Topics** shows each topic once, with its
message rate and latest message; **Stream** shows every message, newest
first. Click a source, message type or topic under **Filters** to show only
that, or search by path, type or content.

### Disarm

Click **Disarm** in the safety pill to stop the robot. Joint sliders become disabled.

## Understanding the Panels

### Safety Pill

Shows the robot's safety state, read from `BB.Safety`, and the one action
that state allows:
- **Arm** when disarmed, **Disarm** when armed
- **Force disarm…**, with a confirmation, when the robot has latched an error
- An error message if arming or disarming fails

### Joints (`joints`)

Reads joint definitions from the robot struct. For each joint:
- Shows current position (degrees for revolute, mm for prismatic)
- Provides a slider respecting joint limits
- Sends position commands via `BB.Actuator.set_position/4`, waiting for the
  actuator to accept each one and displaying the refusal if it doesn't

### 3D view (`visualisation`)

Uses Three.js to render the robot:
- Builds model from robot topology (links, joints, visuals)
- Updates joint positions in real-time via WebSocket
- Supports orbit controls (rotate, pan, zoom)

### Event stream (`event_stream`)

Shows the messages the dashboard receives on the robot's state machine,
sensor, parameter and command topics. Features:
- Topics and Stream views
- Filters by source, message type and topic, and search
- Pause/resume, counting what arrived while paused
- Expandable message details

### Commands (`commands`)

Lists the robot's commands, grouped by category:
- Shows whether each can run now, and why not
- Generates argument forms from the DSL
- Runs and cancels commands, and shows the last result

### Drive (`drive`)

Only there when you ask for it, with `--drive` or a `drive` panel of your
own. While you have control and hold a direction, it calls your `publish`
function with a throttle and turn on every tick, and your `stop` function
when you let go. Unlike the joint sliders it stays enabled while the robot
is disarmed, so send actuator commands from `publish` with the
`BB.Actuator` functions, which a disarmed robot refuses. See
`BB.LiveView.Drive`.

### Parameters (`parameters`)

Displays runtime parameters from `BB.Parameter`:
- A searchable tree of groups, including remote parameters behind bridges
- An editor for each type
- The changes made this session, to revert or copy as config

## Simulation vs Real Hardware

In simulation mode (`simulation: :kinematic`):
- No hardware drivers are started
- Actuators use `BB.Sim.Actuator` with timing based on velocity limits
- Position feedback comes from `OpenLoopPositionEstimator`
- Safety system still requires arming

For real hardware:
- Start the server without `SIMULATE`, or remove the `:simulation` option
- Ensure hardware drivers (controllers, actuators) are properly configured
- The dashboard works identically

## Next Steps

- [Customise the Dashboard's Screens](../how-to/customise-dashboard-layout.md) - Choose your own screens and panels
- [Preview cameras on the dashboard](../how-to/preview-cameras.md) - Show the robot's cameras
- [Write Your Own Panel](../how-to/write-a-custom-panel.md) - Put your own LiveComponent on a screen
- Add authentication to protect the dashboard: see the Authentication
  section of `BB.LiveView.Router`
