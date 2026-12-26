<!--
SPDX-FileCopyrightText: 2026 James Harton

SPDX-License-Identifier: Apache-2.0
-->

# BB.LiveView Usage Rules

`bb_liveview` provides `BB.LiveView.Router.bb_dashboard/2`, a Phoenix LiveView
dashboard for a running [Beam Bots](https://hexdocs.pm/bb) robot — live joint
state, a 3D model, command forms, a PubSub event stream, and arm/disarm safety
controls — and `BB.LiveView.Dashboard`, a DSL extension for declaring the
dashboard's screens in the robot. For BB framework basics, see `bb`'s rules
(`mix usage_rules.sync <file> bb:all`); this file covers only how to mount,
lay out and extend the dashboard.

## Core principles

1. **The router mounts the dashboard; the robot lays it out.** You mount it
   into your host Phoenix app's router with `bb_dashboard/2`, which takes only
   `:robot` and `:ice_servers`. Which screens it has, and which panels are on
   them, is declared in the robot's `dashboard` section (`use BB, extensions:
   [BB.LiveView.Dashboard]`). It is *not* a `BB.Sensor`/`BB.Actuator`/
   `BB.Controller` and does *not* go in the robot's `topology`.
2. **It observes a robot that is already running.** On mount it subscribes to
   the robot's PubSub (`:state_machine`, `:sensor`, `:param`, `:command`) and
   reads live state. The robot's supervision tree must be started separately
   — the dashboard neither starts nor supervises the robot.
3. **Serve the bundled assets at the endpoint, not through the router.** The
   Three.js/CSS bundle must be served by a `Plug.Static` in your endpoint,
   *before* `Plug.Session`. Serving it through the `:browser` pipeline trips
   Phoenix's CSRF cross-origin protection and 403s the `dashboard.js` load.

## Mounting it

Import the macro and mount it inside a `:browser`-piped scope:

```elixir
defmodule MyAppWeb.Router do
  use MyAppWeb, :router
  import BB.LiveView.Router

  scope "/" do
    pipe_through :browser
    bb_dashboard "/robot", robot: MyApp.Robot
  end
end
```

Then add the asset plug to your endpoint, **before** `Plug.Session`:

```elixir
defmodule MyAppWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :my_app

  plug Plug.Static,
    at: "/__bb_assets__",
    from: {:bb_liveview, "priv/static"},
    gzip: false

  # ... plug Plug.Session, ... plug MyAppWeb.Router
end
```

And make sure the robot is supervised in your application:

```elixir
children = [
  {Phoenix.PubSub, name: MyApp.PubSub},
  {MyApp.Robot, []},
  MyAppWeb.Endpoint
]
```

If you mount it by hand, also add `:bb_liveview` to `import_deps` in
`.formatter.exs`; without it, `mix format` adds brackets to `bb_dashboard`
and the `dashboard` DSL.

The igniter installer does all of this except supervising the robot: it
mounts the dashboard, adds the asset plug, imports the formatter rules and
gives the robot a `dashboard` section to start from. `mix igniter.install
bb` supervises the robot, or add it to `children` yourself.

```bash
mix igniter.install bb_liveview --path /robot --robot MyApp.Robot
```

- `--robot` defaults to `{AppPrefix}.Robot` and `--path` to `/`.
- In a project with no router it asks before bootstrapping Phoenix, so pass
  `--auto-phoenix` when running it non-interactively; otherwise it only
  prints the router snippet.
- `--drive` adds a `drive` panel and a stub `{Robot}.Drive` for it to call.
- Running it again changes nothing. It never changes an existing
  `dashboard` section, or a router that already mounts the robot.
- The section it writes always has a `camera()` panel and a Tune screen
  with `parameters()`. Remove them if the robot has no cameras or
  parameters.

Upgrading from 0.6, run `mix igniter.upgrade bb bb_liveview` (use
`bb_liveview@0.7` if `mix.exs` pins `~> 0.6.0` or `== 0.6.2`). If 0.7 is
already in `mix.lock`, run `mix igniter.apply_upgrades
bb_liveview:0.6.2:0.7.0` instead. For
each `bb_dashboard` with `drive:`, it gives the robot the installer's
`dashboard` section with that `drive` panel and takes `drive:` out of the
router. Where it can't (the robot already has a `dashboard` section, the
code isn't written out literally, or the robot is mounted with different
drives), it leaves the code alone and prints what to add.

Optional packages go in your own deps: `{:bb_camera, "~> 0.3"}` to list
cameras, `{:bb_camera_webrtc, "~> 0.1"}` to preview them, and
`{:alarmist, "~> 0.4"}` for the Alarms screen.

## Options

`bb_dashboard/2` takes a path and a keyword list.

| Option | Required | Meaning |
|---|---|---|
| `:robot` | yes | The robot module. Must `use BB` (i.e. export `robot/0`) |
| `:ice_servers` | no | STUN/TURN servers for camera previews: a list of maps (`%{urls: ..., username: ..., credential: ...}`) or a `{module, function, args}` returning one on each mount. None by default |

Mount it more than once for multiple robots — each call gets its own
`live_session`:

```elixir
scope "/" do
  pipe_through :browser
  bb_dashboard "/arm", robot: MyApp.ArmRobot
  bb_dashboard "/base", robot: MyApp.MobileBase
end
```

The `live_session` is named after the robot, so each robot can be mounted
only once per router. Don't put `bb_dashboard` inside your own
`live_session` block: Phoenix doesn't allow nested sessions, and your
`on_mount` hooks wouldn't apply to it. Protect it with pipelines, such as
`pipe_through [:browser, :require_admin]`.

Joint sliders stay disabled until you arm the robot from the safety pill.
A command runs only in the states its `allowed_states` names, and the
dashboard never runs one while the robot is disarming or in error, even if
`allowed_states` includes `:error`; run recovery commands from code. In
error, the safety pill offers *Force disarm*, with a confirmation step,
instead of *Disarm*. All of this is the running robot's safety state, not a
dashboard setting.

## Screens

A robot without a `dashboard` section gets **Operate** and, when it has
parameters, **Tune**. A `dashboard` section replaces them with exactly the
screens it declares. The status strip (the robot's name and connection, a
tab per screen, the alarm count, the running commands, the safety pill and
a light/dark toggle) and the **Events** screen are always there and can't be
configured, and so is an **Alarms** screen while the optional `alarmist` is
running. `:alarms` and `:events` can't be used as screen names.

```elixir
defmodule MyApp.Robot do
  use BB, extensions: [BB.LiveView.Dashboard]

  # ... topology with :head_camera, :battery and :imu sensors, and :home and
  # :stow commands ...

  dashboard do
    screen :operate do
      main do
        visualisation()
        camera :head_camera
      end

      side do
        drive publish: {MyApp.Robot.Drive, :tick}, stop: {MyApp.Robot.Drive, :stop}
        commands [:home, :stow]
        joints()
      end
    end

    screen :monitor do
      layout :grid
      columns 3

      panel {BB.LiveView.Panel.BatteryState, sensor: :battery}, span: {2, 1}
      panel {BB.LiveView.Panel.Imu, sensor: :imu}
    end
  end
end
```

- A `:split` screen (the default) puts every panel in `main` (several
  become tabs) or `side`. A `:grid` screen has no regions and holds panels
  directly, each spanning `span: {columns, rows}`; `columns` (default 4)
  and `span` are only for grids, and a span can't be wider than `columns`.
- A screen's tab label is its name in words (`:arm_status` is "Arm status")
  unless `title` is given. Tabs follow declaration order and the first is
  shown first. The screen is in the URL: `/robot?screen=monitor` opens
  `:monitor`, matched by name, not title; an unknown name opens the first.
- Panels: `visualisation`, `camera`, `commands`, `joints`, `parameters`,
  `drive`, `event_stream`, and `panel` for a panel module. Every panel takes
  `title:`, which is also its tab label in `main`.
- `joints [:a, :b]` shows those movable joints in that order. `commands
  [:x, :y]` chooses which commands appear but not their order: they stay
  grouped by category, alphabetically within each. `parameters [:g,
  [:servos, :left]]` takes top-level group names, nested paths or bridge
  names declared in the robot's `parameters` section; only `parameters()`
  (all) shows groups that components register at runtime. `event_stream
  filter: [:command]` keeps only paths beginning with those roots.
- Ready-made panels for common sensor messages: `panel
  {BB.LiveView.Panel.BatteryState | Imu | PowerState | Range, sensor:
  :name}`. All take `refresh_rate` (default `~u(5 hertz)`), and all but
  `Imu` take `window` (seconds of sparkline history, default 60). Check
  these before writing your own.
- Compiling the robot checks the layout; that every joint (movable only),
  command, sensor and parameter group or bridge a panel names exists; and a
  panel module's options against its `options_schema/0` if the module is
  already compiled. Drive functions are only looked up when the panel is
  shown, and an `event_stream` filter isn't checked. Only the first problem
  is reported.
- The Events screen comes last and shows every message unfiltered. For a
  filtered stream, put `event_stream filter: [...]` on a screen of your own.
- **Alarms** need `{:alarmist, "~> 0.4"}` in your deps. While Alarmist's
  application is running (checked when the page connects), the dashboard
  adds an Alarms screen and an alarm count to the status strip. The screen
  lists every OTP alarm on the node, the robot's own first: those whose id
  is a module beneath the robot's, such as `MyApp.Robot.Alarms.Overheat` or
  `{MyApp.Robot.Alarms.Overheat, :shoulder}`, so name your alarm ids that
  way. It only shows alarms; whatever set one clears it through
  `:alarm_handler`.

## Driving

A `drive` panel's `publish` and `stop` are `{module, function}` pairs:

- While a key or the on-screen pad is held, `publish(robot, throttle, turn)`
  is called `rate` times a second (an integer, default 20), and
  `stop(robot)` when they are all released or control is let go. Throttle
  and turn are in -1..1, multiplied by `throttle_scale` and `turn_scale`
  (default 1.0). Throttle is positive forwards, turn positive to the left.
- **Make `publish` stop by itself.** Ticks come from the browser: if it
  hangs, disconnects or is closed, they stop and `stop` may never be
  called. Each tick should keep the robot moving only briefly, such as a
  velocity command with a short `duration:`. `publish` runs in the
  dashboard's LiveView process, so keep it fast.
- Control can only be taken while the robot is armed. A disarm releases it
  and calls `stop`, and arming again doesn't give it back.
- The functions are looked up when the panel is shown, not when the robot
  compiles; a panel whose functions don't exist says so and is disabled.
- Driving belongs to the robot: every dashboard for a robot with a `drive`
  panel can drive it. Restrict who can open the dashboard with the router's
  pipelines; the drive functions never learn who is driving.

## Writing a panel

A panel module is a `Phoenix.LiveComponent` that does `use
BB.LiveView.Panel` and draws itself in `<.panel>`:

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
          <.value value={Localize.Unit.new!(power.voltage, "volt")} />
        </:cell>
      </.panel>
    </div>
    """
  end
end
```

- `use BB.LiveView.Panel` already does `use Phoenix.LiveComponent` and
  imports `BB.LiveView.Components`; don't add either. Keep `<.panel>`
  inside a plain `<div>`: a LiveComponent's root must be an HTML tag.
- Options are validated against `options_schema/0` (a `Spark.Options`
  schema), and the validated options, defaults included, become assigns.
  Without a schema, any options are accepted. The check runs when the robot
  compiles only if the panel module is compiled by then; one in the web app
  (usually compiled after the robot), or defined later in the robot's file,
  is checked when the dashboard shows it, and shows the error in its place.
  Only a `sensor` option is checked against the robot.
- It is given `@id`, `@title`, `@robot_module`, its options, and
  `@message`/`@messages`: the newest message on the topics it watches
  (`topics/1`, or else its `path` or `sensor` option), at most
  `refresh_rate` times a second. Only topics beneath `[:sensor]`,
  `[:param]`, `[:command]` and `[:state_machine]` can be watched. In
  `topics/1`, build a sensor's topic with
  `BB.LiveView.Panel.sensor_topic(assigns.robot_module, sensor)`: a sensor
  on a link or joint publishes beneath its full path from the root link.
- `refresh_rate` defaults to 5 Hz and is a unit, `refresh_rate: ~u(2
  hertz)` (the `dashboard` section imports `BB.Unit`); a bare number is
  rejected. A panel only accepts it if its schema includes it:
  `sensor_options/0` does, and a schema of your own can add
  `BB.LiveView.Panel.refresh_rate_option()` (and `window_option()` for
  sparklines).
- Build it from the imported components rather than raw HTML:
  - `<.panel title message waiting>`, with `:action` (header controls) and
    `:cell label` slots. Given `message`, it shows `waiting` until the first
    message arrives, and `:let` gets the message's *payload*, not the
    `BB.Message`.
  - `<.value value unit fractional_digits format>`.
  - `<.sparkline id value sample window min max>`. `id` must be unique on
    the page, and `sample` must change with each message, such as
    `@message.monotonic_time`. The browser keeps the history, so it starts
    again on every page load.
  - `<.button variant>`, `<.badge variant>`, `<.spinner>`, `<.empty_state
    message>` and `<.error_message message>`.
- Options can't be named `event`, `id`, `message`, `messages`, `module`,
  `myself`, `robot_module` or `title`.
- A panel that defines `update/2` must hand what it doesn't handle,
  including `%{event: {:messages, _}}`, to `BB.LiveView.Panel.update/3`.
- Don't rely on a panel keeping state while it's off screen, or on its
  being reset. It usually comes back freshly mounted with no history, but
  LiveView may bring it back with its old assigns instead.

## Cameras

The camera panel discovers every camera the robot declares — a `BB.Sensor`
that also implements `BB.Camera` — and previews it over WebRTC with
`bb_camera_webrtc`.

1. **Video does not go through PubSub or the LiveView socket.** Frames reach
   the browser over WebRTC. The socket carries the signalling that sets the
   connection up and any annotation layers (rule 9). PubSub carries capture
   lifecycle events, which the dashboard uses to refresh the camera list, and
   the annotations estimators publish beneath a camera.
2. **Previews need `bb_camera_webrtc`, and a raw `:I420` camera.** Both
   `bb_camera` and `bb_camera_webrtc` are optional. Without `bb_camera` there
   are no cameras; without `bb_camera_webrtc` cameras are listed and the panel
   says how to enable previews. Add `{:decimal, "~> 3.0", override: true}`
   alongside it — Membrane's `ratio` pins `decimal` lower, and only your own
   `mix.exs` can override that.
3. **No STUN or TURN by default.** The browser must reach the robot directly —
   the same network, or a VPN such as Tailscale. A browser behind NAT (a phone
   on mobile data) needs a TURN server, given as `:ice_servers`; prefer the
   `{module, function, args}` form so credentials are read at runtime rather
   than compiled into the router.
4. **Signalling inherits the dashboard's pipeline.** It travels over the
   dashboard's own LiveView socket, so there is no extra route to guard.
5. **A camera that is declared but offline is shown as offline**, not omitted.
   Hiding it would make "no camera fitted" and "the camera is broken" look the
   same.
6. **A `camera` panel previews one camera, or all of them.** `camera
   :head_camera` shows that camera; `camera()` shows one at a time with a
   selector, and a grid on request. It can go on any screen; the default
   Operate screen has one as a tab beside the 3D view when the robot has
   cameras.
7. **Only what is on screen is watched.** Switching screen or tab, choosing
   another camera or pausing stops that stream. Opening the dashboard doesn't
   start a capture: a camera that is running but idle offers a *Start
   capturing* button, one that is already capturing previews straight away,
   and the viewer's own start or pause outranks both. A stream that ends is
   watched again in a fresh session.
8. **The seam is `config :bb_liveview, :camera, MyImplementation`**, a module
   implementing `BB.LiveView.Camera`. The default reaches `bb_camera` and
   `bb_camera_webrtc`; the tests use a double.
9. **Estimator results are drawn over the video as layers.** Any message
   published beneath a watched camera's path whose payload implements
   `BB.Camera.Annotation` becomes a layer, one per publishing path, with its
   own show/hide toggle. Each message replaces its layer, and a layer clears
   when its lifetime has passed since the frame was captured; its toggle goes
   with it, and comes back in the state the viewer left it. A message stamped
   by a node other than the dashboard's is dropped, because its capture time
   is on that node's clock. Nothing needs configuring here: to get an overlay,
   implement the protocol for the payload, in the package that defines it.

## Anti-patterns

- **Don't declare the dashboard in `topology`.** There is no component to
  supervise — it is a `bb_dashboard/2` router mount in the host app, laid out
  by the robot's `dashboard` section and driven by the robot's PubSub.
- **Don't pass `drive:` to `bb_dashboard/2`.** It is ignored, with a
  warning; driving is a `drive` panel in the robot's `dashboard` section.
- **Don't render the dashboard's own components (`BB.LiveView.Components.*`
  LiveComponents) in your own LiveView.** They are internal. Declare a
  screen, and write what's missing as a `BB.LiveView.Panel`.
- **Don't subscribe from a panel.** It runs in the dashboard's process, which
  already subscribes; watch topics with `topics/1` instead.
- **Don't block in a panel's `handle_event/3`.** Every panel and the safety
  pill share one process; use `start_async/3` for slow work.
- **Don't add a stylesheet or JavaScript hook for a panel.** The dashboard's
  page loads only its own; use the `bb-` classes and `var(--bb-*)` colours.
- **Don't hard-code colours.** The theme is dark by default and each browser
  can switch to light; only `var(--bb-*)` colours follow the toggle.
- **Don't serve the assets through the router/`:browser` pipeline.** The
  `Plug.Static` for `/__bb_assets__` belongs in the endpoint ahead of
  `Plug.Session`, or the CSRF check 403s the script.
- **Don't push frames over LiveView.** Don't `push_event/3` image data, don't
  base64 a frame into an assign, and don't publish frames on PubSub. Previews
  play over WebRTC so bulk media never touches the socket.
- **Don't mount against a robot that isn't started.** The module must export
  `robot/0` *and* have its supervision tree running; otherwise the page renders
  but shows no live state and controls do nothing.

## Further reading

- [bb_liveview docs](https://hexdocs.pm/bb_liveview) — including
  [Your First Dashboard](https://hexdocs.pm/bb_liveview/01-your-first-dashboard.html),
  [Customise the Dashboard's Screens](https://hexdocs.pm/bb_liveview/customise-dashboard-layout.html),
  [Write Your Own Panel](https://hexdocs.pm/bb_liveview/write-a-custom-panel.html),
  [Preview Cameras](https://hexdocs.pm/bb_liveview/preview-cameras.html),
  [Dashboard Screens](https://hexdocs.pm/bb_liveview/dashboard-screens.html),
  [Panel Components](https://hexdocs.pm/bb_liveview/panel-components.html)
  (the components, `bb-` classes and colours),
  [How Panels Get Their Messages](https://hexdocs.pm/bb_liveview/how-panels-get-their-messages.html)
  and the [`BB.LiveView.Dashboard` DSL reference](https://hexdocs.pm/bb_liveview/dsl-bb-liveview-dashboard.html)
- `bb`'s rules (`mix usage_rules.sync <file> bb:all`) and the
  [bb docs](https://hexdocs.pm/bb)
