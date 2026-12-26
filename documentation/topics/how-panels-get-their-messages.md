<!--
SPDX-FileCopyrightText: 2026 James Harton

SPDX-License-Identifier: Apache-2.0
-->

# How Panels Get Their Messages

A robot can publish hundreds of messages a second. A person can read a few
numbers a second. This page explains how the dashboard closes that gap for
panels written with `BB.LiveView.Panel`, and what that means for a panel
you write.

## One process, many panels

The dashboard is one LiveView process per open page. Its panels are
LiveComponents, and a LiveComponent isn't a process of its own: it runs in
the LiveView's. So there is exactly one process to subscribe, and it is the
dashboard's.

When the page connects, the dashboard subscribes to four roots of the
robot's PubSub: `[:sensor]`, `[:param]`, `[:command]` and
`[:state_machine]`. Every message published beneath them arrives at the
dashboard process. A panel calling `BB.subscribe/2` itself would subscribe
the same process a second time, and the dashboard would get each of those
messages twice.

## Watching

A panel says what it wants by watching topics. Each time a panel's assigns
are updated (but not when it is handed messages),
`BB.LiveView.Panel.update/3` sends the dashboard process a message
naming the panel, the topics it returned from `topics/1`, and its refresh
rate (`BB.LiveView.Panel.watch/3`). The dashboard keeps one watch per panel.

A topic is a path prefix: a watch on `[:sensor, :base_link]` matches a
message published on `[:sensor, :base_link, :imu]`. For each message that
arrives, the dashboard looks for the watches it matches, and does nothing
more when there are none.

## The refresh rate

A watch with a refresh rate isn't handed each message as it comes. The first
message since the panel's last delivery schedules the next one, one interval
later (200 milliseconds at the default 5 hertz). Until then, each new
message on a path replaces the one waiting on the same path. When the time
comes, the panel is handed the newest message on every path that had one, in
a single update, and the panel renders once.

So a panel renders at most `refresh_rate` times a second however fast its
sensors publish, and the page is sent no more than it can show. The cost is
that a panel sees a sample, not every message: one that counts messages, or
needs each reading, has to be told about each one some other way.

A watch with no refresh rate (`nil`) is handed each message the moment it
arrives. The camera panel watches that way, because it needs every
annotation. A panel of your own can do the same by calling
`BB.LiveView.Panel.watch(socket, topics, nil)` from its own `update/2`,
after any call to
`BB.LiveView.Panel.update/3`: that announces a watch at the panel's refresh
rate, and the dashboard keeps the last watch a panel announces.

## Keeping quiet when nobody is looking

Watches are kept in the socket's private state, not its assigns. A change
to private state doesn't render anything, so a message that no panel on
screen is watching costs the dashboard a lookup, and the browser nothing.

Only the panels on screen are rendered: those on the screen being shown,
and on a split screen, the `main` panel whose tab is selected. When the
screen changes, the dashboard forgets every watch. The panels that come into
view are mounted afresh, and announce their watches again as they are
updated.

That is also why a panel announces its watch on every assigns update rather than
only when its topics change. LiveView can bring back a panel that has just
been removed with the assigns it had, rather than mounting it again, and
that panel would otherwise never watch anything. The dashboard ignores a
watch it already has, so announcing it again costs nothing.

## What a panel can rely on

- `@message` is the newest message the panel has been handed, on any of its
  topics, and `nil` until the first.
- `@messages` holds the newest it has been handed on each path.
- A panel has no history from before it came on screen. One that wants
  history keeps it: in its assigns, or, for a sparkline, in the browser.
- A panel that is off screen is handed nothing.

## Where it doesn't apply

The dashboard's own panels for joints, commands, parameters, the 3D view,
driving and the event stream predate `BB.LiveView.Panel`, and the dashboard
forwards their messages to them itself. Joint positions, for instance, are
gathered and handed over at most 30 times a second, while the event stream
is handed every message so that it can count them.
