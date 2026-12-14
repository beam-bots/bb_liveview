<!--
SPDX-FileCopyrightText: 2026 James Harton

SPDX-License-Identifier: Apache-2.0
-->

# Panel Components

What a panel module is given, and what it has to draw with: the components
in `BB.LiveView.Components`, the dashboard's `bb-` classes, and its colours.
To write a panel, see [How to Write Your Own Panel](../how-to/write-a-custom-panel.md).

## Assigns

A panel module (one that does `use BB.LiveView.Panel`) is given:

| Assign | What it is |
|---|---|
| `@id` | The panel's id on the page, such as `monitor-custom` (see [Panel ids](dashboard-screens.md#panel-ids)) |
| `@title` | The panel's title: `title:` from the DSL, or the last part of the module's name |
| `@robot_module` | The robot module, such as `MyApp.Robot` |
| `@myself` | The component, for `phx-target`, as in any LiveComponent |
| `@message` | The newest message on any topic the panel watches, as a `BB.Message`; `nil` until the first |
| `@messages` | The newest message on each path the panel has been handed, keyed by that path, so a topic that is a prefix can give several; `%{}` until the first |
| Each option | The options from the DSL, checked against `options_schema/0` with its defaults filled in |

`@message` and `@messages` are set by the `update/2` that `use
BB.LiveView.Panel` defines, or by `BB.LiveView.Panel.update/3` called from a
panel's own.

### Names options can't use

The dashboard sets these assigns on every panel, so compiling a robot that
gives a panel module an option by one of these names fails:

`event`, `id`, `message`, `messages`, `module`, `myself`, `robot_module`,
`title`

`title` has its own place in the DSL instead: `panel {Module, options},
title: "..."`.

## `BB.LiveView.Panel`

| | |
|---|---|
| `options_schema/0` (callback) | The `Spark.Options` schema for the panel's options. Without it, the options aren't checked |
| `topics/1` (callback) | The topics to watch, given the assigns. Without it: the `path` option, if the panel declares one in its schema, or the topic of the sensor named by its `sensor` option. Unlike `sensor`, `path` isn't checked when the robot compiles |
| `sensor_options/0` | `sensor` (required) and `refresh_rate`, for a panel that shows a sensor |
| `refresh_rate_option/0` | `refresh_rate`: how often, at most, the panel is handed new messages. Any frequency above zero; 5 hertz by default |
| `window_option/0` | `window`: seconds of history for sparklines; 60 by default. The panel passes it on as `<.sparkline window={@window} />` |
| `sensor_topic/2` | The path a robot's sensor publishes on, given the robot module and the sensor's name |
| `update/3` | The `update/2` that `use BB.LiveView.Panel` defines, for a panel that defines its own |
| `watch/3` | Tells the dashboard which topics to hand the panel, and how often; `update/3` calls it |

## Components

`use BB.LiveView.Panel` imports these. `BB.LiveView.Components` lists every
attribute and slot.

### `<.panel>`

The frame: a title, actions at the right of the header, and a body. Every
panel draws itself in one.

```heex
<div>
  <.panel title={@title} message={@message}>
    <:action><.button phx-click="reset" phx-target={@myself}>Reset</.button></:action>
    <:cell :let={battery} label="Voltage">{battery.voltage}</:cell>
    <:cell :let={battery} label="Status">{battery.power_supply_status}</:cell>
  </.panel>
</div>
```

- Given `message`, the frame shows `waiting` ("Waiting for the first
  message…") until it isn't `nil`, then hands its payload to the inner block
  and each cell, through `:let`. Without `message`, they are given `nil`.
- The inner block comes first in the body, then the cells.
- Cells sit side by side, each at least 140 pixels wide, divided by a rule,
  and wrap onto more rows when the panel is narrow. Each takes `:if` and
  `:for`, so a cell can be left out or repeated.
- The body scrolls when its content is taller than the panel.

Wrap it in a plain element, as above: a LiveComponent's root has to be an
HTML tag, and the dashboard takes that element out of the layout.

### `<.value>`

A reading: a large number, and its unit beside it, in the dashboard's
locale.

```heex
<.value value={Localize.Unit.new!(battery.voltage, "volt")} fractional_digits={2} />
<.value value={battery.charge} unit="Ah" fractional_digits={2} />
<.value value={Localize.Unit.new!(battery.current, "ampere")} class="bb-value-small" />
```

`value` is a `Localize.Unit`, a number with an optional `unit`, or `nil`,
which shows as a dash. A float is rounded to `fractional_digits` (1 by
default) before it is shown, so that a reading just below zero shows as
`0.0` rather than `-0.0`.

### `<.sparkline>`

A line of a reading's recent history.

```heex
<.sparkline
  id={"#{@id}-voltage"}
  value={battery.voltage}
  sample={@message.monotonic_time}
  window={@window}
/>
```

The browser keeps the history: each time `sample` changes, it adds `value`
to the line and drops anything older than `window` seconds (60 by default,
or the panel's own `window` option when it passes `@window` on, as above).
So when the page loads, or the panel comes back on screen, the line holds
only the current reading, and builds up its history from there. Use the
message's `monotonic_time` as `sample`, so that a reading that holds steady
still adds a point. Without `min` and `max` the line is scaled to the
readings in the window. `id` must be unique on the page; building it from
`@id` keeps two copies of the panel apart.

### `<.badge>`

A short status, in capitals.

```heex
<.badge variant="success">OK</.badge>
<.badge variant="danger">Low</.badge>
```

`variant` is `muted` (outlined, the default), `success`, `warning` or
`danger` (filled with the dashboard's colour for each).

### `<.button>`

```heex
<.button phx-click="reset" phx-target={@myself}>Reset</.button>
<.button variant="primary" type="submit" disabled={@saving?}>Save</.button>
<.button variant="danger" class="bb-button-small" phx-click="stop" phx-target={@myself}>Stop</.button>
```

`variant` is `outline` (the default), `primary`, `warning` or `danger`.
`type` is `button` unless given; other attributes, such as `phx-click`, go
on the `<button>`.

### `<.empty_state>`, `<.error_message>` and `<.spinner>`

```heex
<.empty_state message="No readings yet" />
<.error_message :if={@error} message={@error} />
<.spinner :if={@saving?} />
```

A quiet, centred message for a panel with nothing to show; a message
outlined in the colour for danger; a spinning circle for something under
way.

## Classes

The components above are drawn with these, and they can be used on their
own:

| Class | On | What it does |
|---|---|---|
| `bb-mono` | any element | The dashboard's monospaced face |
| `bb-muted` | any element | The quieter text colour |
| `bb-reading-note` | text beside a reading | Small, bold, quieter text, such as "Not measured" |
| `bb-value-small` | `<.value>` | A smaller number and unit |
| `bb-panel-subtitle` | text in the `action` slot | A line of status in the header, such as a count |
| `bb-button-small` | `<.button>` | A shorter button |
| `bb-input` | `<input>` | A text or number field |
| `bb-select` | `<select>` | A drop-down |
| `bb-slider` | `<input type="range">` | A range slider in the dashboard's colours, which follows the theme as a browser's own slider doesn't |
| `bb-toggle` | `<label>` | An on/off switch; see below |
| `bb-segmented` | a container | A row of choices, one of them chosen; see below |

A toggle is a checkbox and a `bb-toggle-slider` inside the label:

```heex
<label class="bb-toggle">
  <input type="checkbox" checked={@enabled?} phx-click="toggle" phx-target={@myself} />
  <span class="bb-toggle-slider"></span>
</label>
```

A segmented control is a `bb-segment` for each choice, with
`aria-pressed="true"` on the chosen one:

```heex
<div class="bb-segmented" role="group" aria-label="Units">
  <button
    :for={unit <- ["volt", "millivolt"]}
    type="button"
    class="bb-segment"
    aria-pressed={to_string(@unit == unit)}
    phx-click="unit"
    phx-value-unit={unit}
    phx-target={@myself}
  >
    {unit}
  </button>
</div>
```

## Colours and sizes

The dashboard is dark by default, and the light/dark toggle in the status
strip switches the colours below, apart from the primary button's and the
`-ink` colours of text on a filled background, which are the same in both.
Use them with `var()`, in a `style` attribute:

```heex
<span style="color: var(--bb-warn)">Check the fuse</span>
```

| Custom property | What it is |
|---|---|
| `--bb-bg` | The page behind the panels |
| `--bb-tile` | A panel's background |
| `--bb-tile-2` | A control's background, inside a panel |
| `--bb-line` | Rules and borders |
| `--bb-line-strong` | Borders that should stand out, such as a field's |
| `--bb-text` | Text |
| `--bb-muted` | Quieter text |
| `--bb-accent` | Titles, links and lines, such as a sparkline's |
| `--bb-teal` | A second accent, for links under the pointer |
| `--bb-button`, `--bb-button-ink` | A primary button, and the text on it |
| `--bb-ok`, `--bb-ok-ink` | Good, and the text on it |
| `--bb-warn`, `--bb-warn-ink` | Needs attention, and the text on it |
| `--bb-crit`, `--bb-crit-ink` | Danger, and the text on it |
| `--bb-font`, `--bb-font-mono` | The faces, Atkinson Hyperlegible Next and Mono where they are installed |
| `--bb-radius-sm`, `--bb-radius`, `--bb-radius-lg` | Corner radii: 5, 8 and 10 pixels |
| `--bb-gap` | The usual gap between things, 10 pixels |
| `--bb-control-height` | A button's or field's height, 38 pixels |

## What a panel can't add

- **A stylesheet.** The dashboard's page loads only its own. Use the
  classes and custom properties above, and a `style` attribute for the
  rest.
- **A JavaScript hook.** The page runs only the dashboard's own JavaScript,
  so `phx-hook` can't name a hook of your own. `<.sparkline>` uses the one
  panels have.
- **A subscription.** A panel runs in the dashboard's LiveView process, so
  it is handed messages rather than subscribing; see
  [How Panels Get Their Messages](../topics/how-panels-get-their-messages.md).
