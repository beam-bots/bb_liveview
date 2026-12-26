<!--
SPDX-FileCopyrightText: 2026 James Harton

SPDX-License-Identifier: Apache-2.0
-->

# How to Upgrade to 0.7

0.7 moves the dashboard's layout into the robot module: a `dashboard`
section declares its screens and the panels on them. A robot without one
gets default screens, so most projects only need a new version number. A
project that used `bb_dashboard`'s `drive:` option has more to do, by hand
or with the upgrader.

## The quick way

```sh
mix igniter.upgrade bb bb_liveview
```

0.7 needs `bb` 0.38 or later. Updating `bb_liveview` updates `bb` with
it, and naming both makes that explicit. `igniter.upgrade` stays within the
versions `mix.exs` allows, and says nothing when that keeps `bb_liveview`
where it is: if yours says `~> 0.6.0`, `== 0.6.2` (which
`mix igniter.install bb_liveview@0.6.2` writes) or similar, run
`mix igniter.upgrade bb bb_liveview@0.7` instead. Check afterwards that
`mix.lock` has `bb_liveview` at 0.7. The project needs `igniter` as a
dependency, which `mix igniter.install` adds.

This updates the dependencies and, for each `bb_dashboard` with `drive:`,
gives the robot a `dashboard` section with a `drive` panel, removes
`drive:` from the router and imports `bb_liveview`'s formatter rules.
Where it can't safely do that, it leaves the code as it is and prints what
to change by hand. It may write the panel as `drive(publish: ...)`, with
brackets; `mix format` takes them off.

`igniter.upgrade` only runs the upgrader when it is the one updating
`bb_liveview`. If 0.7 is already in `mix.lock`, because you updated it
another way, run the upgrader yourself:

```sh
mix igniter.apply_upgrades bb_liveview:0.6.2:0.7.0
```

It changes nothing else, so read [Driving is per robot](#driving-is-per-robot)
and [What looks different](#what-looks-different) afterwards.

## What you have to do

| If you… | Then |
|---|---|
| Mount the dashboard with `bb_dashboard` and nothing more | [Update the dependency](#step-1-update-the-dependency) |
| Pass `drive:` to `bb_dashboard` | Also [move it into a `drive` panel](#step-2-move-drive-into-a-drive-panel) |
| Pass `bb_dashboard` any option besides `robot:`, `drive:` and `ice_servers:` | Remove it: 0.6 ignored it, and 0.7 fails to compile |
| Installed `bb_liveview` by hand rather than with its installer | Also [check the formatter](#step-3-check-the-formatter) |
| Call `BB.LiveView.Drive` yourself | See [Drive](#if-you-called-bb-liveview-drive) |
| Render the dashboard's components in a LiveView of your own | See [Components](#if-you-rendered-the-dashboard-s-components) |
| Restyle the dashboard from your own stylesheet | See [Styles](#if-you-restyled-the-dashboard) |

## Step 1: Update the dependency

In `mix.exs`:

```elixir
{:bb_liveview, "~> 0.7"}
```

0.7 needs `bb` 0.38 or later, so update both:

```sh
mix deps.update bb bb_liveview
```

## Step 2: Move `drive:` into a `drive` panel

`bb_dashboard` no longer takes `drive:`. Compiling a router that still
passes it warns, and the dashboard has no drive panel:

```text
warning: bb_dashboard no longer takes `:drive`, and ignores it. Add a `drive` panel
with the same options to the robot's `dashboard` section instead, ...
```

A build with `--warnings-as-errors`, as `mix check` and most CI run, fails
until `drive:` is gone from the router.

Driving is now a `drive` panel, with the same options. Given a router
like this:

```elixir
bb_dashboard "/robot",
  robot: MyRobot,
  drive: [publish: {MyRobot.Drive, :tick}, stop: {MyRobot.Drive, :stop}]
```

take `drive:` out of the router:

```elixir
bb_dashboard "/robot", robot: MyRobot
```

and add the dashboard extension and a `dashboard` section to the robot,
with the options in a `drive` panel:

```elixir
defmodule MyRobot do
  use BB, extensions: [BB.LiveView.Dashboard]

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

  # ...
end
```

This is the section the installer and the upgrader write. It gives the
robot the screens it had by default, with the drive panel above commands.
A robot without `drive:` doesn't need one, but to start from it rather
than write it out, run `mix bb_liveview.install --robot MyRobot`: with the
dashboard already mounted, it only adds the section to the robot.

Declaring a `dashboard` section replaces the default screens, rather than
adding to them, so the robot gets exactly the screens it declares:

- `camera()` gives Operate a camera tab even when the robot has no cameras,
  saying so in its frame. Leave it out if the robot has none.
- **Tune** is shown whether or not the robot has parameters. Leave it out
  if it has none.

[How to Customise the Dashboard's Screens](customise-dashboard-layout.md)
shows what else a screen can hold.

`publish` and `stop` are called as before: `publish(robot, throttle, turn)`
on every tick and `stop(robot)` when driving stops. `rate`,
`throttle_scale` and `turn_scale` are options of the panel too.

## Step 3: Check the formatter

`screen :operate do` and panels with options, such as `drive publish:
...`, are written without brackets, as above. For
`mix format` to leave it that way, import `bb_liveview`'s formatter rules
in `.formatter.exs`:

```elixir
[
  import_deps: [:bb, :bb_liveview, :phoenix],
  # ...
]
```

`mix igniter.install bb_liveview` adds this, in 0.6 as in 0.7, so a project
it installed already has it.

## Driving is per robot

In 0.6, driving belonged to a mount: a robot mounted from two routers could
have `drive:` in one and not the other. In 0.7 it belongs to the robot.
Every dashboard for a robot whose `dashboard` section has a `drive` panel
can drive it, wherever it is mounted. A robot can be mounted only once in a
router, as in 0.6.

If some of the people who can open the dashboard shouldn't drive the robot:

- mount the dashboard only behind pipelines that let in people who may
  drive it, as in the [Authentication](BB.LiveView.Router.html#module-authentication) example; or
- make `publish` refuse when the robot isn't in a state to be driven.

The drive functions are given only the robot, not who is driving, so they
can't tell one person from another.

In 0.6 the drive panel called `publish` whether or not the robot was
armed. In 0.7 control can only be taken while the robot is armed, and
disarming releases control and calls `stop`.

## If you called `BB.LiveView.Drive`

Its `new!/1` and the `%BB.LiveView.Drive{}` struct are gone, and its
other functions are internal to the dashboard. A `drive` panel's
options are the drive now. Call your `publish` and `stop` functions
directly.

## If you rendered the dashboard's components

The LiveComponents behind the dashboard's panels, under
`BB.LiveView.Components` (`Safety`, `JointControl`, `Visualisation`,
`EventStream` and the rest), are no longer public: they are internal to the
dashboard, and can change in any release. The function components in
`BB.LiveView.Components` itself are public, and are what panels are built
from, but two have changed:

- `widget/1` is gone, replaced by `panel/1`. Rename `<:actions>` to
  `<:action>`, and put a `<.spinner />` in the body where you used
  `loading`. See `BB.LiveView.Components.panel/1` for its `cell` slot and
  `message`.
- `empty_state/1` no longer takes `icon`.

Build the page out of the dashboard instead. Declare a screen for what you
showed, with the built-in panels, and write the rest as panel modules with
`BB.LiveView.Panel`; see
[How to Write Your Own Panel](write-a-custom-panel.md).

## If you restyled the dashboard

The dashboard's page loads only its own stylesheet, so a stylesheet of
yours doesn't reach it. Its colours and classes have changed too: see
[Panel Components](../reference/panel-components.md) for the ones panels
can use.

## What looks different

- A **status strip** runs across the top: the robot's name, the connection
  status, a tab for each screen, the running commands, the safety pill and
  a light/dark toggle.
- The panels are on **screens**: by default Operate, and Tune when the
  robot has parameters; or the ones the robot declares. The screen is in
  the URL, as `?screen=tune`.
- The **event stream** has a screen of its own, **Events**, always the last.
- With the optional [`alarmist`](https://hex.pm/packages/alarmist) in your
  dependencies, an **Alarms** screen lists the node's active alarms, and
  the status strip counts them.
- The dashboard is **dark** unless switched to light, and remembers the
  choice in the browser.
- The **safety pill** arms and disarms the robot, in place of the safety
  panel.
- In the drive panel, **Esc** releases control, as the button does.
