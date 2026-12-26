<!--
SPDX-FileCopyrightText: 2025 James Harton

SPDX-License-Identifier: Apache-2.0
-->

<img src="https://github.com/beam-bots/bb/blob/main/logos/beam_bots_logo.png?raw=true" alt="Beam Bots Logo" width="250" />

# BB.LiveView

[![CI](https://github.com/beam-bots/bb_liveview/actions/workflows/ci.yml/badge.svg)](https://github.com/beam-bots/bb_liveview/actions/workflows/ci.yml)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache--2.0-green.svg)](https://opensource.org/licenses/Apache-2.0)
[![Hex version badge](https://img.shields.io/hexpm/v/bb_liveview.svg)](https://hex.pm/packages/bb_liveview)
[![Hexdocs badge](https://img.shields.io/badge/docs-hexdocs-purple)](https://hexdocs.pm/bb_liveview)
[![REUSE status](https://api.reuse.software/badge/github.com/beam-bots/bb_liveview)](https://api.reuse.software/info/github.com/beam-bots/bb_liveview)
[![Ask DeepWiki](https://deepwiki.com/badge.svg)](https://deepwiki.com/beam-bots/bb_liveview)

Interactive LiveView dashboard for [Beam Bots](https://github.com/beam-bots/bb) robots. Mount a full control interface into any Phoenix application with a route and an asset plug, or let the installer do both.

## Features

- **Screens** - Operate, Tune (when the robot has parameters) and Events by default; declare your own screens and panels in the robot with the `dashboard` DSL
- **Status Strip** - Safety, running commands and screen tabs, the same on every screen
- **Alarms** - The node's active alarms, the robot's own first, with the optional [`alarmist`](https://hex.pm/packages/alarmist)
- **Safety Controls** - Arm/disarm robot with visual state indicators
- **Joint Control** - Real-time sliders for all movable joints with position feedback
- **3D Visualisation** - Interactive Three.js view with orbit controls showing live robot pose
- **Drive** - Hold-to-drive with the arrow keys, WASD or an on-screen pad, as a `drive` panel
- **Event Stream** - Monitor PubSub messages with filtering and pause/resume
- **Command Execution** - Dynamic forms for robot commands based on DSL definitions
- **Parameter Editor** - View and modify runtime parameters with type-specific controls
- **Light and Dark Themes** - Dark by default, remembered per browser
- **Cameras** - Discovers the robot's cameras and previews them over WebRTC, with the optional [`bb_camera_webrtc`](https://hex.pm/packages/bb_camera_webrtc)

## Installation

The quickest way is the installer, which mounts the dashboard, serves its
assets and gives the robot a `dashboard` section to start from (add
`--drive` for a drive panel):

```sh
mix igniter.install bb_liveview
```

Or add `bb_liveview` to your dependencies in `mix.exs` and follow the Quick
Start:

```elixir
def deps do
  [
    {:bb_liveview, "~> 0.6.2"}
  ]
end
```

## Quick Start

### 1. Add the dashboard route

In your Phoenix router, import the macro and mount the dashboard:

```elixir
defmodule MyAppWeb.Router do
  use MyAppWeb, :router
  import BB.LiveView.Router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {MyAppWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  scope "/" do
    pipe_through :browser
    bb_dashboard "/robot", robot: MyApp.Robot
  end
end
```

### 2. Serve the bundled assets

Add the static plug to your endpoint, **before** `Plug.Session`:

```elixir
defmodule MyAppWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :my_app

  # ... other plugs ...

  # Add this BEFORE Plug.Session
  plug Plug.Static,
    at: "/__bb_assets__",
    from: {:bb_liveview, "priv/static"},
    gzip: false

  plug Plug.Session, ...
  plug MyAppWeb.Router
end
```

### 3. Start your robot

Start the robot in your application with its own child spec:

```elixir
defmodule MyApp.Application do
  use Application

  def start(_type, _args) do
    children = [
      # ... other children ...
      {MyApp.Robot, []},
      MyAppWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: MyApp.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
```

To try it without hardware, start it as `{MyApp.Robot, simulation: :kinematic}`.
If `mix bb.add_robot` wrote a `robot_opts/0` helper, use
`{MyApp.Robot, robot_opts()}`.

### 4. Visit the dashboard

Navigate to `http://localhost:4000/robot` to see your robot dashboard.

### 5. Lay out your screens

The dashboard is declared in the robot, alongside its joints, sensors and
commands. Until you declare it, you get a default layout. Add the
`BB.LiveView.Dashboard` extension and a `dashboard` section to take it
over. This is the section the installer writes, and it shows the same
screens as the default:

```elixir
defmodule MyApp.Robot do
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

  # ... topology, sensors, commands ...
end
```

From here every screen is yours to arrange. Add screens, pick which joints,
commands and parameter groups each panel shows, put a sensor's readings on
screen, add a drive panel, or write panels of your own. Mistakes are caught
at compile time: a panel that names a joint, command or sensor the robot
doesn't have is a compile error. See [Screens](#screens) below.

## Multiple Robots

Mount multiple dashboards for different robots:

```elixir
scope "/" do
  pipe_through :browser
  bb_dashboard "/arm", robot: MyApp.ArmRobot
  bb_dashboard "/base", robot: MyApp.MobileBase
end
```

## Configuration Options

The `bb_dashboard/2` macro accepts the following options:

| Option | Required | Description |
|--------|----------|-------------|
| `:robot` | Yes | The robot module (must `use BB`) |
| `:ice_servers` | No | STUN/TURN servers for camera previews; see [Cameras](#cameras) |

## Screens

Without a `dashboard` section the dashboard has an **Operate** screen (the
3D view, with a camera tab when the robot has cameras, beside the commands
and joints), a **Tune** screen when the robot has parameters, and an
**Events** screen.

A `:split` screen, like Operate above, has a `main` region whose panels are
tabs and a `side` region whose panels stack. A `:grid` screen lays its
panels out in columns, each spanning as many columns and rows as you give
it:

```elixir
dashboard do
  screen :operate do
    # ... as above ...
  end

  screen :wall do
    title "Wall"
    layout :grid
    columns 4

    visualisation span: {2, 2}
    camera :head_camera, span: {2, 2}
    commands [:home, :stow], span: {2, 1}
    joints [:shoulder, :elbow]
    panel {BB.LiveView.Panel.BatteryState, sensor: :battery}, title: "Battery"
    panel {BB.LiveView.Panel.Imu, sensor: :imu}, title: "IMU"
    event_stream filter: [:command], title: "Commands", span: {4, 1}
  end
end
```

Declaring any screen replaces the default ones, so write out every screen
you want, Tune included. The status strip, the Alarms screen (when Alarmist
is running) and the Events screen are always there. See
[Customise the Dashboard's Screens](https://hexdocs.pm/bb_liveview/customise-dashboard-layout.html),
[Write a Custom Panel](https://hexdocs.pm/bb_liveview/write-a-custom-panel.html)
and the [DSL reference](https://hexdocs.pm/bb_liveview/dsl-bb-liveview-dashboard.html).

## Dashboard Components

### Safety Pill

Shows the robot's safety state in the status strip, with the one action that state allows:

- **Disarmed** - Robot is safe, no motion possible; **Arm**
- **Armed** - Robot is ready to accept commands; **Disarm**
- **Error** - A disarm failed or the robot's supervision gave up, so hardware may not be safe; **Force disarm…**, after a confirmation

### Joint Control

Shows all movable joints with:

- Current position (degrees for revolute, mm for prismatic)
- Target slider with min/max limits from joint definition
- "SIM" badge for joints without hardware actuators
- Controls disabled when robot is disarmed

### 3D Visualisation

Interactive Three.js renderer showing:

- Robot geometry from visual definitions (boxes, cylinders, spheres)
- Real-time joint position updates via forward kinematics
- Orbit controls (drag to rotate, scroll to zoom, right-drag to pan)
- Reset View button to restore default camera position

### Drive

A panel for driving a robot by hand. Add it to a screen in the robot's
`dashboard` section, naming the functions that drive it. Put it in a screen
you already declare: a `dashboard` section replaces the default screens, so
one with only a drive screen loses the rest. Here it joins the Operate and
Tune screens the installer writes:

```elixir
dashboard do
  screen :operate do
    main do
      visualisation()
      camera()
    end

    side do
      drive publish: {MyRobot.Drive, :tick}, stop: {MyRobot.Drive, :stop}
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

- Nothing is captured until you press **Take control**, and never while typing in a form field
- Hold the arrow keys, WASD (by position, so any keyboard layout) or the on-screen pad for throttle and turn
- While a key is held the browser sends a tick 20 times a second (`:rate`), and `publish(robot, throttle, turn)` is called with each in -1..1, multiplied by `:throttle_scale` and `:turn_scale` (both 1.0 unless given); `stop(robot)` is called when you let go, release control (**Release** or Esc), or the window loses focus
- Throttle is positive forwards and turn positive to the left
- You can only take control while the robot is armed. Disarming releases control and calls `stop`, and arming again doesn't give it back
- The same contract as bb_tui's drive extension, so one pair of functions serves both

Ticks stop arriving if the browser goes away, so `publish` should keep the robot moving only briefly after each one. See `BB.LiveView.Drive`.

Before 0.7.0 the drive was the `:drive` option of `bb_dashboard`. `mix igniter.upgrade bb_liveview` moves it into the robot's `dashboard` section for you while it updates the dependency, and `mix igniter.apply_upgrades bb_liveview:0.6.2:0.7.0` does the same once 0.7 is already installed; see [Upgrade to 0.7](https://hexdocs.pm/bb_liveview/upgrade-to-0-7.html) to do it by hand.

### Cameras

When the robot declares cameras (with [`bb_camera`](https://hex.pm/packages/bb_camera)),
the default Operate screen gains a Camera tab that previews them over WebRTC,
and a `camera` panel previews them on any screen you declare. Previews need
the optional `bb_camera_webrtc` package:

```elixir
{:bb_camera_webrtc, "~> 0.1"},
# Membrane's `ratio` pins `decimal` lower; only your own mix.exs can override it.
{:decimal, "~> 3.0", override: true}
```

- Only the camera on screen is streamed, and an idle camera isn't started until you ask
- Video travels over WebRTC; the LiveView socket carries only the signalling
- No STUN or TURN servers by default, so the browser must reach the robot directly; pass `:ice_servers` for a browser behind NAT

See the [Preview Cameras](https://hexdocs.pm/bb_liveview/preview-cameras.html) guide.

### Sensor Panels

A `panel` shows a panel module's view of a sensor's readings:

```elixir
panel {BB.LiveView.Panel.PowerState, sensor: :battery}, title: "Battery"
```

- `BB.LiveView.Panel.BatteryState` - charge, voltage and current, and whether it's charging
- `BB.LiveView.Panel.PowerState` - voltage and current, with sparklines
- `BB.LiveView.Panel.Imu` - orientation as roll, pitch and yaw, angular velocity and acceleration
- `BB.LiveView.Panel.Range` - the distance a range sensor reads

Write your own with `use BB.LiveView.Panel`; see
[Write Your Own Panel](https://hexdocs.pm/bb_liveview/write-a-custom-panel.html).

### Alarms

An **Alarms** screen, and an alarm count in the status strip coloured by
the most severe, while [Alarmist](https://hex.pm/packages/alarmist) is
running. Alarmist is optional; add it to your dependencies to turn them on:

```elixir
{:alarmist, "~> 0.4"}
```

The screen lists every alarm on the node, the robot's own first, then the
most severe, each with its level, its name, its description and how long it
has been set (unknown for one set before the page opened). An alarm is the
robot's own when its id is a module beneath the robot's, such as
`MyApp.Robot.Alarms.Overheat`, or a tuple starting with one, such as
`{MyApp.Robot.Alarms.Overheat, :shoulder}`. Alarms are the OTP kind, set
through `:alarm_handler` by `os_mon`, libraries or your own code, so the
screen shows them whoever set them. The dashboard only shows alarms:
clearing one is up to whatever set it. See `BB.LiveView.Alarms`.

### Event Stream

Real-time PubSub message monitor:

- **Topics** view: each topic's message type, rate and latest message
- **Stream** view: every message, newest first, grouping repeats
- Filters by source, message type and topic, and search
- Pause/Resume, counting what arrived while paused; Clear

### Command Panel

Execute robot commands defined in the DSL:

- Grouped by category, showing how many of each can run at once
- Each command says whether it can run now, and why not
- Dynamic form generation based on command arguments
- Run and Cancel, with the last result

### Parameters

View and edit runtime parameters:

- A searchable tree of groups, including remote bridge parameters
- Type-specific controls (toggles, sliders, text inputs)
- Real-time updates via PubSub
- Changes made this session, to revert or copy as config

## Styling

The dashboard brings its own stylesheet, with a dark and a light theme. The
toggle in the status strip switches between them and remembers the choice in
the browser. The page loads only that stylesheet, so a stylesheet of your
own doesn't reach it. A panel of your own is styled with the dashboard's
`bb-` classes and `var(--bb-*)` colours, which follow the theme; see
[Panel Components](https://hexdocs.pm/bb_liveview/panel-components.html).

The dashboard names Atkinson Hyperlegible Next and Mono as its fonts but
doesn't bundle them; install them, or it falls back to the system's.

## Development

To run the development server with the test robot:

```bash
cd bb_liveview
mix deps.get
cd assets && npm install && cd ..
mix phx.server
```

Visit `http://localhost:4000` to see the dashboard with a simulated WidowX-200 style robot arm.

The server serves the built files in `priv/static` and doesn't rebuild
them. After changing anything in `assets/`, run `mix assets.build` (live
reload picks up the result), and commit the rebuilt files.

## Requirements

- Elixir ~> 1.19
- Phoenix LiveView ~> 1.0
- `bb` ~> 0.38, and a robot module using its DSL

## Documentation

- [Your First Dashboard](https://hexdocs.pm/bb_liveview/01-your-first-dashboard.html) - getting started tutorial
- [Customise the Dashboard's Screens](https://hexdocs.pm/bb_liveview/customise-dashboard-layout.html) - declaring screens and panels
- [Write Your Own Panel](https://hexdocs.pm/bb_liveview/write-a-custom-panel.html) - a panel module of your own, with `BB.LiveView.Panel`
- [Upgrade to 0.7](https://hexdocs.pm/bb_liveview/upgrade-to-0-7.html) - moving `drive:` into the robot, by hand
- [Dashboard Screens and Layout](https://hexdocs.pm/bb_liveview/dashboard-screens.html) - how screens are laid out, and every compile-time check
- [Panel Components](https://hexdocs.pm/bb_liveview/panel-components.html) - what a panel is given, the HEEx components, classes and colours
- [Preview Cameras](https://hexdocs.pm/bb_liveview/preview-cameras.html) - camera previews over WebRTC
- [How the dashboard's assets are served](https://hexdocs.pm/bb_liveview/how-dashboard-assets-are-served.html) - why they're served from the endpoint
- [How Panels Get Their Messages](https://hexdocs.pm/bb_liveview/how-panels-get-their-messages.html) - watching topics, and the refresh rate
- [`BB.LiveView.Dashboard` DSL reference](https://hexdocs.pm/bb_liveview/dsl-bb-liveview-dashboard.html) - every screen and panel option

Full API documentation is available at [HexDocs](https://hexdocs.pm/bb_liveview).
