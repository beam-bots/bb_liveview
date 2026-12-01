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
- mounts the dashboard in your router at `/robot`, in a scope that uses the
  `:browser` pipeline
- adds a `Plug.Static` to your endpoint that serves the dashboard's
  JavaScript and CSS from `/__bb_assets__/`

Your router now contains:

```elixir
scope "/" do
  pipe_through [:browser]
  import BB.LiveView.Router
  bb_dashboard("/robot", robot: MyApp.Robot)
end
```

The dashboard shows `MyApp.Robot`, where `MyApp` is your application's
module prefix. If your robot has another name, pass it with `--robot`:

```bash
mix igniter.install bb_liveview --path /robot --robot MyApp.Arm
```

Without `--path`, the dashboard is mounted at `/`.

[How the dashboard's assets are served](how-dashboard-assets-are-served.html)
explains why the assets are served from the endpoint rather than the router.

### Starting from nothing

If you don't have a Phoenix application yet, create one with a robot and the
dashboard in one command:

```bash
mix igniter.new my_app --install bb,bb_liveview --auto-phoenix --backend binary --yes
cd my_app
mix deps.get
```

`--auto-phoenix` sets up a minimal Phoenix application and mounts the
dashboard at `/`, so visit `http://localhost:4000/` instead of `/robot` in
Step 3. `--backend binary` answers `bb`'s question about which Nx backend to
use. The `mix deps.get` fetches Phoenix's dependencies, which the installer
adds but doesn't fetch.

### Without Igniter

The README's [Quick Start](readme.html#quick-start) lists the same changes
to make by hand.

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

You'll see the dashboard with all components:

- **Safety panel** (top left) - Shows current state, arm/disarm buttons
- **Joint control** (left) - Sliders for each joint
- **3D visualisation** (centre) - Interactive robot view
- **Event stream** (right) - Real-time PubSub messages
- **Commands** (bottom) - Forms for executing commands
- **Parameters** (bottom right) - Runtime parameter editor

## Step 4: Interact with the Robot

### Arm the Robot

Click the **Arm** button in the safety panel. The status changes from "Disarmed" to "Idle".

### Move Joints

With the robot armed, drag the joint sliders. The 3D visualisation updates in real-time, and you'll see `JointState` messages in the event stream.

### Execute Commands

If your robot defines commands (like `move_to`), fill in the form fields and click execute. Results appear below the form.

### Monitor Events

The event stream shows all PubSub messages. Use the filter input to narrow by path (e.g., `sensor.shoulder`).

### Disarm

Click **Disarm** to safely stop the robot. Joint sliders become disabled.

## Understanding the Components

### Safety Component

Subscribes to `[:state_machine]` and `[:safety]` channels. Displays:
- Current operational state
- Arm/disarm buttons (enabled based on state)
- Error messages if disarm fails

### Joint Control Component

Reads joint definitions from the robot struct. For each joint:
- Shows current position (degrees for revolute, mm for prismatic)
- Provides a slider respecting joint limits
- Sends position commands via `BB.Actuator.set_position/4`, waiting for the
  actuator to accept each one and displaying the refusal if it doesn't

### 3D Visualisation Component

Uses Three.js to render the robot:
- Builds model from robot topology (links, joints, visuals)
- Updates joint positions in real-time via WebSocket
- Supports orbit controls (rotate, pan, zoom)

### Event Stream Component

Subscribes to all robot PubSub channels. Features:
- Path-based filtering
- Pause/resume
- Expandable message details
- Auto-scroll

### Command Component

Generates forms from command definitions:
- Reads arguments from DSL
- Validates input types
- Shows execution results

### Parameters Component

Displays runtime parameters from `BB.Parameter`:
- Grouped by category
- Editable values
- Real-time updates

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

- [Customise Dashboard Layout](../how-to/customise-dashboard-layout.md) - Create a custom layout
- Add authentication to protect the dashboard
- Deploy to production with proper asset compilation
