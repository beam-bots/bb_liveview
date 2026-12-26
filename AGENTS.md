<!--
SPDX-FileCopyrightText: 2025 James Harton

SPDX-License-Identifier: Apache-2.0
-->

# AGENTS.md

This file provides guidance to AI coding agents when working with code in this repository.

## Project Overview

BB.LiveView is a Phoenix LiveView dashboard library for Beam Bots robots. It provides a self-contained, mountable dashboard with real-time robot control and visualisation.

## Architecture

### Router (`lib/bb/live_view/router.ex`)

Provides `bb_dashboard/2` macro that generates:
- An asset route at `<path>/__bb_assets__/:file`
- LiveView route with robot module in session

The layout requests assets from `/__bb_assets__/` at the site root. The
generated asset route matches those requests only when the dashboard is
mounted at `/`. Even there, `protect_from_forgery` in the `:browser`
pipeline blocks `dashboard.js` from loading in a `<script>` tag. Serve
assets through `Plug.Static` in the endpoint, as the installer and `dev/`
do. `BB.LiveView.Plugs.Static` reads the file from a route parameter, so it
can't be plugged into an endpoint. `documentation/topics/` explains this
for users.

### Screens DSL (`lib/bb/live_view/dashboard.ex`)

`BB.LiveView.Dashboard` is a Spark extension (`use BB, extensions:
[BB.LiveView.Dashboard]`) with one `dashboard` section of `screen`s. A
screen is `:split` (`main` and `side` regions) or `:grid` (bare panels with
`span: {columns, rows}`). Every panel entity targets
`BB.LiveView.Dashboard.Panel`, told apart by `type` (set with
`auto_set_fields`); `panel Module` or `panel {Module, opts}` is a panel
module (see Panels below), split into `component` and `options` by the
entity's `transform`. The section imports `BB.Unit`, for `refresh_rate:
~u(2 hertz)`.

`Transformers.ValidateDashboard` checks layouts and that panels name real
movable joints, commands, sensors and parameter groups/bridges. A panel
module's options mustn't use a name the dashboard assigns, and an option
called `sensor` must name a sensor. They are checked against its
`options_schema/0` only if `Code.ensure_compiled/1` can load the module,
which within one app waits for it to compile; the alias in the robot's body
then makes the panel a compile-time dependency of the robot, so changing
the panel recompiles the robot. One from an app compiled after the robot,
or defined later in the robot's file, isn't checked against its schema
until it renders, so `DashboardLive` checks options again when it builds
the panels and shows a panel whose options don't suit (or whose module
isn't loaded) as an error rather than crashing. It is a transformer, not a
verifier, because Spark verifiers only warn.

`Dashboard.screens/2` is what the LiveView renders: the declared screens, or
`default_screens/1` (Operate, plus Tune when the robot has parameters),
followed by the fixed Alarms screen (when `alarms?: true`) and Events
screen. `:alarms` and `:events` are reserved.

### Dashboard (`lib/bb/live_view/dashboard_live.ex`)

Main LiveView that:
- Subscribes to robot PubSub channels (`:state_machine`, `:sensor`, `:param`, `:command`)
- Renders the status strip (connection, screen tabs, the alarm count while
  Alarmist is running, `RunningCommands`, `Safety`, theme toggle) and the
  screen named by `?screen=`
- Renders only the active screen, and on a split screen only the selected
  `main` panel (plus every `Cameras` panel, hidden, so it can stop its
  watches). Panel ids are `"<screen>-<type>"`, with `-2`, `-3`… for repeats.
- Routes messages to the rendered panels of each type via `send_update/3`
  (`send_panels/4`). `send_update` to a component that has gone only logs
  at debug level, so nothing would say an update was lost
- Hands panels that watch topics the newest message on each (see Panels)
- Changes screen in two steps when the current screen has cameras: it tells
  them `visible: false` first, because a LiveComponent has no terminate
  callback to stop its watches

### Components (`lib/bb/live_view/components/`)

| Component | File | Purpose |
|-----------|------|---------|
| Safety | `safety.ex` | The status strip's safety pill; re-reads `BB.Safety.state/1` on every transition and arms/disarms with `start_async` |
| RunningCommands | `running_commands.ex` | The status strip's running commands, from `BB.Command.list/1` |
| JointControl | `joint_control.ex` | Joint sliders with position feedback |
| Visualisation | `visualisation.ex` | 3D robot view (Three.js) |
| EventStream | `event_stream.ex` | PubSub message monitor |
| Command | `command.ex` | Command execution forms |
| Parameters | `parameters.ex` | Runtime parameter editor |
| Cameras | `cameras.ex` | Camera discovery and WebRTC previews |
| Drive | `drive.ex` | Hold-to-drive, from a `drive` panel's `publish` and `stop` functions |
| Alarms | `alarms.ex` | The Alarms screen's list, and `status/1`, the status strip's alarm count |

Panels take their DSL selection as `only` (joints, commands, parameter
groups, camera) or `filter` (event stream).

### Panels (`lib/bb/live_view/panel.ex`, `lib/bb/live_view/panel/`)

`BB.LiveView.Panel` is the public way to write a panel, and the
message-type panels (`Panel.PowerState`, `Panel.BatteryState`, `Panel.Imu`,
`Panel.Range`) are written with it. The components above predate it and
are to move onto it one at a time. A panel is a LiveComponent that does
`use BB.LiveView.Panel`, draws itself in `<.panel>` (a function component in
`components.ex`, with `action` and `cell` slots; given `message` it shows a
waiting state until the first, and hands cells the payload), and is built
from `<.value>` (a `Localize.Unit` split into number and unit with
`to_parts`, falling back to splitting `to_string` for compound units) and
`<.sparkline>` (history kept by the `Sparkline` hook in the browser).

Watching: on every update, a panel sends its own process
`{BB.LiveView.Panel, :watch, id, cid, {topics, interval_ms}}` —
`watch/3` — and `DashboardLive` keeps a watch per panel id in the socket's
private state (`put_private`, so a message no panel shows causes no render).
Each `{:bb, path, message}` clause calls `deliver/3`: a watch matches when
the path starts with one of its topics. With no interval (Cameras) the
message is handed over at once; otherwise the newest message per path waits
until a `{BB.LiveView.Panel, :flush, id, ref}` the first one scheduled, and
goes over as `send_update(cid, event: {:messages, [{path, message}]})`. The
ref means a flush left from a replaced watch does nothing. Watches are
forgotten in `show_screen/2` and pruned to the panels on screen in
`assign_panels/1`. A panel re-announces on every update rather than only
when its topics change, because LiveView can revive a removed component with
its old assigns before the client confirms it destroyed it, and the
dashboard ignores a watch it already has. Only the four subscribed roots can
be watched. `sensor_topic/2` turns a sensor name into `[:sensor | path]` from
`BB.Robot`'s topology; sensors in the robot's `sensors` section aren't in
`robot.sensors` and publish on `[:sensor, name]`.

### JavaScript (`assets/js/`)

- `app.js` - LiveView setup with hooks
- `hooks/visualisation.js` - Three.js integration hook
- `hooks/camera_player.js` - camera previews: `bb_camera_webrtc`'s player plus session tagging, ICE servers, latency and frame-rate display
- `camera/playback.js` - the camera player's browser-free helpers
- `camera/annotations.js` - the annotation overlay's browser-free helpers:
  layer state, the expiry timer, primitives to SVG shapes, and the layer
  toggles
- `visualisation/` - Three.js scene builder and robot model
- `hooks/sparkline.js` - a sparkline's history, added to when the server renders a new `data-sample`
- `sparkline/history.js` - the sparkline's browser-free helpers: trimming the window, and points to draw
- `hooks/event_histogram.js` - dragging across the event stream's chart, pushed to the server as a window of bars
- `event_stream/histogram.js` - the chart's browser-free helpers: the bar under the pointer, and the window a drag covers
- `pixels/device_pixel.js` - publishes one screen pixel as `--bb-device-px`, for CSS that rounds sizes to whole screen pixels on scaled screens

### Cameras (`lib/bb/live_view/camera.ex`)

`BB.LiveView.Camera` is the whole camera surface: the behaviour the dashboard
consumes (`available?/0`, `discover/1`, `webrtc_available?/0`, `watch/3`,
`signal/2`, `unwatch/1`, `stream_message?/1`, `stream_event/2`,
`annotation/1`), the functions built on it, and the seam
(`config :bb_liveview, :camera`) that decides who implements it.
`BB.LiveView.Camera.BBCamera` reaches the real `bb_camera` and
`bb_camera_webrtc` through `Module.concat/1` behind `Code.ensure_loaded?/1`,
which is what keeps both packages optional. `bb_camera` is required at
`~> 0.3` when present, the first release with `BB.Camera.Annotation`, so
`available?/0` is the only check annotations need.

Previews play over WebRTC. Frames never touch PubSub or the LiveView socket;
the socket carries signalling and annotation layers. The dashboard's
LiveView process calls `BB.Camera.WebRTC.watch/4` and `unwatch/3` itself,
and is the browser's peer on each stream's signalling channel (started with
`Signaling.start/0`, unlinked, never `new/0`). The stream's messages —
Membrane's signalling, its `:ended`, its `:DOWN` — arrive at the LiveView,
which never matches on them:
`Camera.stream_message?/1` says whether to forward one to the Cameras
component, and `Camera.stream_event/2` tells the component what it means for
a watch (`{:signal, map}`, `:ended` or `nil`).

The Cameras component owns the watches (it runs in the dashboard's process);
`DashboardLive` forwards the stream messages to it. Each watch is a numbered
session that is part of the `<video>` id, so a re-watch replaces the element
and the `CameraPlayer` hook with it. A stream that ends after signalling is
re-watched at once; one that ends before is retried with `send_update_after`.
See `documentation/how-to/preview-cameras.md`.

Annotations ride on the `[:sensor]` subscription the dashboard already has —
a second subscription per camera topic would deliver every message twice.
Each Cameras panel watches its watched cameras' topics with
`BB.LiveView.Panel.watch/3` and no refresh rate, so the dashboard hands it
every message published on or beneath one of them; `watched_camera_above/2`
keeps those strictly beneath, since a camera's own topic carries its
lifecycle. The component drops a message whose envelope `node` isn't
this node — its `monotonic_time` is from another clock, as `bb`'s estimator
server also refuses — and takes those whose payload `Camera.annotation/1`
describes (via `BB.Camera.Annotation.impl_for/1`). It pushes each as
`annotation-<video id>`: one layer per path, replaced whole, with a `label`
(the path's last element) and a `ttl` computed on the server from the
envelope's `monotonic_time`, because the browser can't read the BEAM's
clock. The hook draws layers into an SVG overlay (`<video id>-overlay`,
`phx-update="ignore"`) whose `preserveAspectRatio` follows the video's
`object-fit`, and the layer toggles into `<video id>-layers`, also ignored by
the server, from the same layer state — so a toggle goes when its layer is
cleared or expires. Which layers the viewer hid is kept in the bundle by
layer path for as long as the page is open, so a layer that comes back, or a
camera watched again in a new session, keeps the viewer's choice. Hiding
never reaches the server.

`BB.LiveView.SyntheticCamera` (in `test/support`) implements the same seam
with no camera and no WebRTC: it reports each watch to the test, and the test
plays the camera's half of the signalling (`to_browser/2`, `end_stream/1`).
`BB.LiveView.WebRTCRobot` is a real robot with `BB.Camera.Synthetic`, for
testing `BBCamera` against the real packages.

### Alarms (`lib/bb/live_view/alarms.ex`)

`BB.LiveView.Alarms` reads the node's OTP alarms from Alarmist, an optional
dependency reached through `Module.concat/1`, so the package compiles
without it. There is no fallback to SASL's `:alarm_handler`: without
Alarmist's application running, `available?/0` is false, `subscribe/0`
answers `:unavailable`, `DashboardLive` keeps `@alarms` at `nil`, and
neither the Alarms screen nor the status strip's count appears. Alarmist's
snapshot has no levels or set times, so levels come from asking
`get_alarm_ids/1` level by level, and an alarm set before the page opened
has `set_at: nil`.

`DashboardLive` subscribes in `mount` and recognises changes in its
catch-all `handle_info` by asking `Alarms.event/1`, the way it asks
`Camera.stream_message?/1`. An alarm is the robot's own
(`Alarm.belongs_to?/2`) when its type is a module beneath the robot's.
The dashboard only shows alarms: acknowledging and silencing belong to
`bb_alarmist`, which doesn't exist as a package yet.

Alarmist can't be stopped cleanly once its handler is installed, so
`AlarmsUnavailableTest` stands in for a node without it by stubbing
`Alarms.subscribe/0` with Mimic, globally, and is not async. Alarmist
reports an alarm it forgets (a removed managed alarm) with state
`:unknown`, which `event/1` treats as a clear.

### Static Assets (`priv/static/`)

Pre-built CSS and JS bundles, served by the host endpoint's `Plug.Static`
at `/__bb_assets__/` (see Router above). `BB.LiveView.Plugs.Static` only
answers the route `bb_dashboard` generates.

## Common Commands

```bash
# Run all checks
mix check --no-retry

# Run tests
mix test
mix test path/to/test.exs:42

# Run the JavaScript tests
cd assets && npm test

# Build assets
cd assets && npm run build && npm run build:css

# Run dev server
mix phx.server
```

## Key Patterns

### Component Updates

Components receive updates via `send_update/3` with an `:event` key:

```elixir
send_update(JointControl,
  id: "joint_control",
  event: {:positions_updated, positions}
)
```

Components handle these in their `update/2` callback:

```elixir
def update(%{event: {:positions_updated, positions}}, socket) do
  # Handle the event
  {:ok, socket}
end
```

### PubSub Integration

The dashboard subscribes to BB PubSub and forwards messages:

```elixir
# In mount
BB.subscribe(robot_module, [:sensor])

# In handle_info
def handle_info({:bb, [:sensor | _], %BB.Message{} = msg}, socket) do
  # Forward to relevant components
end
```

### JS Hook Communication

Server pushes events to JS hooks via `push_event/3`:

```elixir
{:ok, push_event(socket, "positions_updated", %{positions: data})}
```

JS hooks receive via `handleEvent`:

```javascript
this.handleEvent("positions_updated", ({ positions }) => {
  this.robot.setJointValues(positions);
});
```

### Direct Notifications for Responsiveness

For fast UI updates (e.g., slider → visualisation), bypass PubSub with direct messages:

```elixir
# In component
send(self(), {:joint_position_changed, positions})

# In parent LiveView
def handle_info({:joint_position_changed, positions}, socket) do
  send_update(Visualisation, id: "visualisation", event: {:positions_updated, positions})
  {:noreply, socket}
end
```

## Testing

Tests use `phoenix_test` for LiveView testing:

```elixir
defmodule BB.LiveView.SafetyTest do
  use BB.LiveView.FeatureCase

  test "shows disarmed state", %{conn: conn} do
    conn
    |> visit("/")
    |> assert_has("[data-role=safety-status]", text: "Disarmed")
  end
end
```

Test support files in `test/support/`:
- `feature_case.ex` - phoenix_test setup
- `test_robot.ex` - Mock robot for testing
- `test_endpoint.ex` - Test Phoenix endpoint
- `test_router.ex` - Test router with dashboard mounted

### JavaScript tests

The browser-free helpers under `assets/js/` are unit tested with Node's
built-in runner: `npm test` in `assets/` runs `node --test` over
`assets/test/**/*.test.js`, which mirrors `assets/js/` and is outside
anything esbuild bundles. There are no test dependencies — `node:test` and
`node:assert` only — and no DOM: a helper that would touch one is split into
a pure function that describes the result, tested here, and a DOM write in
the hook. Timers are driven with `mock.timers` and an injected clock, never
real time. `mix check` runs them as `npm_test`, and CI runs them in the
shared workflow's `npm test` job. Node comes from `nodejs` in
`.tool-versions`.

## Dev Server

The `dev/` directory contains a standalone development server:

- `dev/dev/application.ex` - Starts BB.Supervisor with test robot
- `dev/dev/test_robot.ex` - WidowX-200 style simulated robot, with a `BB.Camera.Synthetic` camera
- `dev/dev_web/` - Phoenix endpoint and router

Run with `BB_VERSION=local mix phx.server` (uses `Dev.Application` in dev environment).
It stays bound to 127.0.0.1.

## Asset Pipeline

Assets are built with esbuild:

```bash
cd assets
npm run build        # JS → priv/static/dashboard.js
npm run build:css    # CSS → priv/static/dashboard.css
```

Three.js is bundled into the main JS file (~1.1MB unminified).

The camera player is imported as `bb_camera_webrtc/assets/player.js`, a bare
specifier resolved through `NODE_PATH=../deps:../..` in the npm scripts:
`deps/` holds it when it comes from Hex, and under `BB_VERSION=local` it is the
sibling checkout, which Mix doesn't copy into `deps/`.

## Dependencies

Key dependencies:
- `phoenix_live_view` - LiveView framework
- `bb` - Beam Bots core (robot DSL, runtime, PubSub)
- `jason` - JSON encoding for JS communication
- `bb_camera`, `bb_camera_webrtc` (optional) - cameras and their WebRTC previews
- `alarmist` (optional) - the node's OTP alarms, for the Alarms screen and the status strip's count
- `three` (npm) - 3D visualisation

## File Locations

| What | Where |
|------|-------|
| Router macro | `lib/bb/live_view/router.ex` |
| Installer and upgrader | `lib/mix/tasks/bb_liveview.{install,upgrade}.ex`, sharing `lib/bb/live_view/igniter.ex` (the `dashboard` section both write) |
| Main LiveView | `lib/bb/live_view/dashboard_live.ex` |
| Screens DSL | `lib/bb/live_view/dashboard.ex`, `lib/bb/live_view/dashboard/` |
| Components | `lib/bb/live_view/components/*.ex` |
| Panel toolkit | `lib/bb/live_view/panel.ex` |
| Message-type panels | `lib/bb/live_view/panel/*.ex` |
| Shared components | `lib/bb/live_view/components.ex` |
| Layouts | `lib/bb/live_view/layouts.ex` |
| Static plug | `lib/bb/live_view/plugs/static.ex` |
| Alarms | `lib/bb/live_view/alarms.ex`, `lib/bb/live_view/alarms/alarm.ex` |
| Camera contract | `lib/bb/live_view/camera.ex` |
| Default camera implementation | `lib/bb/live_view/camera/bb_camera.ex` |
| Camera player hook | `assets/js/hooks/camera_player.js` |
| Synthetic camera | `test/support/synthetic_camera.ex` |
| JS hooks | `assets/js/hooks/*.js` |
| JS tests | `assets/test/**/*.test.js` |
| Three.js code | `assets/js/visualisation/*.js` |
| CSS | `assets/css/dashboard.css` (imports `base.css` tokens, `shell.css`, `components/*.css`) |
| Built assets | `priv/static/` |
| Dev server | `dev/` |

## Licensing headers

Every source file must carry an SPDX header — a `#`-style comment for code, an
HTML comment for Markdown, or a `<file>.license` sidecar for files that can't
hold comments (binaries, JSON, lockfiles). `mix check` runs `reuse lint` and
fails the build if one is missing.

When you create a new file, its `SPDX-FileCopyrightText` line must credit **the
user you are working for** — not you (the agent), and not this repo's original
author. Take their name from `git config user.name` (add their `user.email` if
you include one) and use the current year. Match the neighbouring files'
`SPDX-License-Identifier` (usually `Apache-2.0`):

```
SPDX-FileCopyrightText: <current year> <your user's name>

SPDX-License-Identifier: Apache-2.0
```

Never copy an existing file's copyright line onto a new file — that credits the
wrong person. When you only edit an existing file, leave its headers unchanged.
