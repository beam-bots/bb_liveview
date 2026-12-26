# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.EventStream do
  @moduledoc false

  # LiveComponent for watching the messages a robot publishes.
  #
  # Two views of the same messages:
  #
  # - **Topics** - one row per publishing path, with its message type, rate
  #   over the last 30 seconds, the age of its newest message and a summary of
  #   it. An estimator nested under a camera publishes beneath the camera's
  #   path, so it gets a row of its own.
  # - **Stream** - every message, newest first. Consecutive messages on the
  #   same path within the same second can be grouped into one row.
  #
  # Above both, a chart of messages per second over the last minute, stacked
  # by message type or topic. It counts what arrives before the stream's
  # debounce, as the rates do. Dragging across it pauses and narrows the
  # views to that window: the stream to its messages, the topics to those that
  # published in it.
  #
  # Facets on the left narrow both views (and the chart) by source, message
  # type and topic; a search box matches path, type and content. Pausing
  # freezes the view while messages keep arriving, and resuming shows them.
  #
  # The `filter` assign limits the panel to messages whose path starts with one
  # of the given atoms; `nil` shows everything.
  #
  # Messages are kept for a minute, up to a thousand of them.

  use Phoenix.LiveComponent

  @default_flush_interval_ms 500
  @summary_fields 3
  @summary_value_length 24
  @default_debounce_window_ms 1000
  @default_refresh_interval_ms 1000
  @retention_ms 60_000
  @max_messages 1000
  @max_rows 150
  @max_topics 200
  @rate_window_s 30
  @histogram_s 60
  @active_ms 2000
  @max_string_bytes 200

  @facets [source: "Source", type: "Message type", topic: "Topic"]
  @facet_names %{"source" => :source, "type" => :type, "topic" => :topic}
  @facet_modes %{"hide" => :hide, "only" => :only}
  @no_facet_filters %{source: %{}, type: %{}, topic: %{}}
  @views %{"stream" => :stream, "topics" => :topics}
  @stack_bys %{"topic" => :topic, "type" => :type}
  @type_hues %{
    "Estimator.Odometry" => 215,
    "Estimator.Pose" => 160,
    "Parameter.Changed" => 185,
    "Sensor.BatteryState" => 110,
    "Sensor.Imu" => 300,
    "Sensor.JointState" => 140,
    "Sensor.LaserScan" => 75,
    "Sensor.PowerState" => 240,
    "Sensor.Range" => 40,
    "StateMachine.Transition" => 0
  }

  @impl Phoenix.LiveComponent
  def mount(socket) do
    {:ok,
     assign(socket,
       title: "Events",
       filter: nil,
       clock: {System, :monotonic_time, [:millisecond]},
       flush_interval_ms: @default_flush_interval_ms,
       debounce_window_ms: @default_debounce_window_ms,
       refresh_interval_ms: @default_refresh_interval_ms,
       paused: false,
       frozen: nil,
       new_count: 0,
       pending: [],
       messages: [],
       topics: %{},
       last_seen: %{},
       trailing: %{},
       flush_scheduled: false,
       refresh_scheduled: false,
       view: :topics,
       group: true,
       query: "",
       facet_filters: @no_facet_filters,
       expanded: nil,
       stack_by: :type,
       selection: nil
     )}
  end

  @impl Phoenix.LiveComponent
  def update(%{event: {:new_message, path, message}}, socket) do
    if wanted?(path, socket.assigns.filter) do
      now = now(socket)

      socket =
        socket
        |> record_topic(path, message, now)
        |> receive_message(path, message, now)

      {:ok, socket}
    else
      {:ok, socket}
    end
  end

  # The newest message held back by the debounce window for a path + payload
  # type, shown once the window closes.
  def update(%{event: {:trailing, key}}, socket) do
    case Map.pop(socket.assigns.trailing, key) do
      {nil, _trailing} ->
        {:ok, socket}

      {{path, message}, trailing} ->
        {:ok,
         socket
         |> assign(:trailing, trailing)
         |> accept_message(path, message, now(socket))}
    end
  end

  def update(%{event: :flush}, socket) do
    now = now(socket)

    socket =
      socket
      |> assign(
        messages: socket.assigns.pending ++ socket.assigns.messages,
        pending: [],
        flush_scheduled: false
      )
      |> prune(now)
      |> schedule_refresh()
      |> derive_unless_paused()

    {:ok, socket}
  end

  def update(%{event: :refresh}, socket) do
    socket =
      socket
      |> assign(:refresh_scheduled, false)
      |> prune(now(socket))
      |> schedule_refresh()
      |> derive_unless_paused()

    {:ok, socket}
  end

  def update(assigns, socket) do
    {:ok, socket |> assign(assigns) |> derive()}
  end

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div class="bb-event-stream" data-role="event-stream">
      <div class="bb-panel-header">
        <h2 class="bb-panel-title">{@title}</h2>
        <span class="bb-panel-subtitle" data-role="event-count">{count_text(@shown_count)}</span>
        <div class="bb-panel-actions">
          <button
            type="button"
            class="bb-button bb-button-small"
            data-role="clear-messages"
            phx-click="clear"
            phx-target={@myself}
          >
            Clear
          </button>
        </div>
      </div>

      <div class="bb-panel-body bb-event-body">
        <div class="bb-event-layout">
          <aside class="bb-event-facets" data-role="event-facets" aria-label="Filters">
            <div class="bb-event-facets-header">
              <h3 class="bb-event-facets-title">Filters</h3>
              <button
                :if={@filtered?}
                type="button"
                class="bb-button bb-button-small"
                data-role="clear-filters"
                phx-click="clear_filters"
                phx-target={@myself}
              >
                Clear filters
              </button>
            </div>
            <p class="bb-event-facets-hint">Click a value to show only it. − hides it.</p>

            <section
              :for={facet <- @facets}
              class="bb-event-facet"
              data-role="event-facet"
              data-facet={facet.facet}
            >
              <h4 class="bb-event-facet-label">{facet.label}</h4>
              <div
                :for={value <- facet.values}
                class="bb-event-facet-value"
                data-role="facet-value"
                data-value={value.value}
                data-state={value.state}
              >
                <button
                  type="button"
                  class="bb-event-facet-only"
                  aria-pressed={to_string(value.state == :only)}
                  phx-click="facet"
                  phx-value-facet={facet.facet}
                  value={value.value}
                  phx-value-mode="only"
                  phx-target={@myself}
                >
                  <.swatch facet={facet.facet} value={value.value} />
                  <span class="bb-event-facet-name">{value.value}</span>
                </button>
                <span class="bb-event-facet-count">{value.count}</span>
                <button
                  type="button"
                  class="bb-event-facet-hide"
                  title={if value.state == :hide, do: "Show again", else: "Hide"}
                  aria-label={"#{if value.state == :hide, do: "Show", else: "Hide"} #{value.value}"}
                  aria-pressed={to_string(value.state == :hide)}
                  phx-click="facet"
                  phx-value-facet={facet.facet}
                  value={value.value}
                  phx-value-mode="hide"
                  phx-target={@myself}
                >
                  {if value.state == :hide, do: "+", else: "−"}
                </button>
              </div>
            </section>
          </aside>

          <div class="bb-event-main">
            <section
              class="bb-event-histogram"
              data-role="event-histogram"
              style={"--bb-event-bars: #{length(@histogram.bars)}"}
            >
              <div class="bb-event-histogram-header">
                <h3 class="bb-event-histogram-title">Messages per second</h3>
                <span class="bb-event-histogram-caption" data-role="histogram-caption">
                  {@histogram.caption}
                </span>
                <span class="bb-event-histogram-stack">Stack by</span>
                <div class="bb-segmented" role="group" aria-label="Stack by">
                  <button
                    :for={{stack_by, label} <- [type: "Type", topic: "Topic"]}
                    type="button"
                    class="bb-segment"
                    data-role="histogram-stack"
                    aria-pressed={to_string(@stack_by == stack_by)}
                    phx-click="stack_by"
                    phx-value-by={stack_by}
                    phx-target={@myself}
                  >
                    {label}
                  </button>
                </div>
              </div>
              <div
                id={"#{@id}-histogram"}
                class="bb-event-histogram-chart"
                data-role="histogram-chart"
                data-bars={length(@histogram.bars)}
                phx-hook="EventHistogram"
                phx-target={@myself}
              >
                <div
                  :for={bar <- @histogram.bars}
                  class={["bb-event-bar", not bar.selected? && "bb-event-bar-outside"]}
                  data-role="histogram-bar"
                  data-total={bar.total}
                  title={bar.title}
                >
                  <span
                    :for={segment <- bar.segments}
                    class="bb-event-bar-segment"
                    style={"height: #{segment.percent}%; --bb-event-hue: #{hue(segment.category)}"}
                  >
                  </span>
                </div>
                <div
                  :if={@histogram.selection}
                  class="bb-event-histogram-selection"
                  data-role="histogram-selection"
                  style={"left: #{@histogram.selection.left}%; width: #{@histogram.selection.width}%"}
                >
                </div>
              </div>
              <div class="bb-event-histogram-axis">
                <span>−60 s</span>
                <span>−45 s</span>
                <span>−30 s</span>
                <span>−15 s</span>
                <span>{if @paused, do: "paused", else: "now"}</span>
              </div>
              <div class="bb-event-histogram-footer">
                <span
                  :for={category <- @histogram.legend}
                  class="bb-event-legend-item"
                  data-role="histogram-legend"
                >
                  <.swatch facet={@stack_by} value={category} />
                  {category}
                </span>
                <span class="bb-event-histogram-spacer"></span>
                <%= if @histogram.selection do %>
                  <span class="bb-event-histogram-selected" data-role="selection-text">
                    {@histogram.selection.text}
                  </span>
                  <button
                    type="button"
                    class="bb-button bb-button-small"
                    data-role="clear-selection"
                    phx-click="clear_selection"
                    phx-target={@myself}
                  >
                    Clear selection
                  </button>
                <% else %>
                  <span class="bb-muted">Drag across the chart to inspect a time window</span>
                <% end %>
              </div>
            </section>

            <div class="bb-event-toolbar">
              <div class="bb-segmented" role="group" aria-label="View">
                <button
                  :for={{view, label} <- [topics: "Topics", stream: "Stream"]}
                  type="button"
                  class="bb-segment"
                  data-role="event-view"
                  aria-pressed={to_string(@view == view)}
                  phx-click="select_view"
                  phx-value-view={view}
                  phx-target={@myself}
                >
                  {label}
                </button>
              </div>

              <form
                id={"#{@id}-search"}
                class="bb-event-search" phx-change="search" phx-submit="search" phx-target={@myself}>
                <input
                  type="search"
                  name="query"
                  value={@query}
                  class="bb-input"
                  placeholder="Search path, type or content"
                  aria-label="Search messages"
                  autocomplete="off"
                  phx-debounce="200"
                />
              </form>

              <button
                :if={@view == :stream}
                type="button"
                class={["bb-button", @group && "bb-button-primary"]}
                data-role="toggle-group"
                title="Collapse repeats of the same path within each second"
                aria-pressed={to_string(@group)}
                phx-click="toggle_group"
                phx-target={@myself}
              >
                Group
              </button>

              <button
                type="button"
                class={["bb-button", @paused && "bb-button-primary"]}
                data-role="toggle-pause"
                phx-click="toggle_pause"
                phx-target={@myself}
              >
                {if @paused, do: "Resume", else: "Pause"}
                <span :if={@paused and @new_count > 0} class="bb-event-new" data-role="new-count">
                  {new_count_text(@new_count)}
                </span>
              </button>
            </div>

            <div :if={@view == :topics} class="bb-event-table bb-event-topics" data-role="event-topics">
              <div class="bb-event-columns">
                <span>Topic</span>
                <span class="bb-event-col-type">Type</span>
                <span class="bb-event-col-rate">Rate · 30 s</span>
                <span class="bb-event-col-last">Last</span>
                <span class="bb-event-col-latest">
                  <span>Latest</span>
                  <span class="bb-event-stats">{length(@topic_rows)} topics</span>
                </span>
              </div>
              <div class="bb-event-rows">
                <div
                  :for={row <- @topic_rows}
                  class="bb-event-row"
                  data-role="event-row"
                  data-topic={row.key}
                  aria-expanded={to_string(@expanded == row.row_key)}
                >
                  <button
                    type="button"
                    class="bb-event-row-button"
                    phx-click="expand"
                    phx-value-row={row.row_key}
                    phx-target={@myself}
                  >
                    <span class="bb-event-topic">
                      <span class={["bb-event-dot", row.active? && "bb-event-dot-active"]}></span>
                      <span class="bb-event-path">{row.key}</span>
                    </span>
                    <span class="bb-event-type bb-event-col-type">{row.message.short_type}</span>
                    <span class="bb-event-col-rate">
                      <span class="bb-event-rate-spark" data-role="rate-spark" aria-hidden="true">
                        <span :for={height <- row.spark} style={"height: #{height}%"}></span>
                      </span>
                      <span class="bb-event-rate">{row.rate}</span>
                    </span>
                    <span class="bb-event-col-last bb-muted">{row.last}</span>
                    <span class="bb-event-summary bb-event-col-latest">{row.message.summary}</span>
                  </button>
                  <.fields
                    :if={@expanded == row.row_key}
                    message={row.message}
                    note="latest message, updating live"
                  />
                </div>
              </div>
            </div>

            <div :if={@view == :stream} class="bb-event-table bb-event-stream-view" data-role="event-messages">
              <div class="bb-event-columns">
                <span>Time</span>
                <span>Path</span>
                <span class="bb-event-col-type">Type</span>
                <span class="bb-event-col-count">Count</span>
                <span class="bb-event-col-latest">
                  <span>Payload</span>
                  <span class="bb-event-stats">{length(@stream_rows)} rows</span>
                </span>
              </div>
              <div class="bb-event-rows">
                <div
                  :for={row <- @stream_rows}
                  class="bb-event-row"
                  data-role="event-row"
                  data-path={row.message.path}
                  aria-expanded={to_string(@expanded == row.row_key)}
                >
                  <button
                    type="button"
                    class="bb-event-row-button"
                    phx-click="expand"
                    phx-value-row={row.row_key}
                    phx-target={@myself}
                  >
                    <span class="bb-event-timestamp bb-muted">{row.message.timestamp}</span>
                    <span class="bb-event-path">{row.message.path}</span>
                    <span class="bb-event-type bb-event-col-type">
                      <.swatch facet={:type} value={row.message.short_type} />
                      <span>{row.message.short_type}</span>
                    </span>
                    <span class="bb-event-col-count">
                      <span :if={row.count > 1} class="bb-event-group-count" data-role="group-count">
                        ×{row.count}
                      </span>
                    </span>
                    <span class="bb-event-summary bb-event-col-latest">{row.message.summary}</span>
                  </button>
                  <.fields
                    :if={@expanded == row.row_key}
                    message={row.message}
                    note={row.count > 1 && "latest of #{row.count}"}
                    members={row.members}
                  />
                </div>
              </div>
            </div>

            <div :if={@empty?} class="bb-empty-state">
              <p class="bb-empty-state-message">
                {cond do
                  @paused -> "Paused - no new messages"
                  @filtered? -> "Nothing matches these filters."
                  true -> "Waiting for messages..."
                end}
              </p>
            </div>
          </div>
        </div>
      </div>
    </div>
    """
  end

  @impl Phoenix.LiveComponent
  def handle_event("toggle_pause", _params, %{assigns: %{paused: true}} = socket) do
    {:noreply,
     socket
     |> assign(paused: false, frozen: nil, new_count: 0, selection: nil)
     |> schedule_refresh()
     |> derive()}
  end

  def handle_event("toggle_pause", _params, socket) do
    {:noreply, pause(socket)}
  end

  def handle_event("clear", _params, socket) do
    {:noreply,
     socket
     |> assign(
       messages: [],
       pending: [],
       topics: %{},
       new_count: 0,
       expanded: nil,
       selection: nil
     )
     |> clear_frozen()
     |> derive()}
  end

  def handle_event("stack_by", %{"by" => by}, socket) do
    {:noreply, socket |> assign(:stack_by, Map.fetch!(@stack_bys, by)) |> derive()}
  end

  # Bars are numbered from the oldest, and the window is pinned to the moment
  # the view froze, so a drag keeps selecting the seconds under the pointer.
  def handle_event("select_window", %{"from" => from, "to" => to}, socket)
      when is_integer(from) and is_integer(to) do
    socket = pause(socket)
    oldest = last_whole_second(socket.assigns.frozen.at) - @histogram_s + 1
    [first, last] = Enum.sort([from, to]) |> Enum.map(&(oldest + clamp_bar(&1)))

    {:noreply, socket |> assign(:selection, {first, last}) |> derive()}
  end

  def handle_event("clear_selection", _params, socket) do
    {:noreply, socket |> assign(:selection, nil) |> derive()}
  end

  def handle_event("select_view", %{"view" => view}, socket) do
    {:noreply, socket |> assign(view: Map.fetch!(@views, view), expanded: nil) |> derive()}
  end

  def handle_event("toggle_group", _params, socket) do
    {:noreply, socket |> assign(group: not socket.assigns.group, expanded: nil) |> derive()}
  end

  def handle_event("search", %{"query" => query}, socket) do
    {:noreply, socket |> assign(:query, query) |> derive()}
  end

  def handle_event("facet", %{"facet" => facet, "value" => value, "mode" => mode}, socket) do
    facet = Map.fetch!(@facet_names, facet)
    mode = Map.fetch!(@facet_modes, mode)

    facet_filters =
      Map.update!(socket.assigns.facet_filters, facet, fn states ->
        if states[value] == mode,
          do: Map.delete(states, value),
          else: Map.put(states, value, mode)
      end)

    {:noreply, socket |> assign(:facet_filters, facet_filters) |> derive()}
  end

  def handle_event("clear_filters", _params, socket) do
    {:noreply, socket |> assign(facet_filters: @no_facet_filters, query: "") |> derive()}
  end

  def handle_event("expand", %{"row" => row}, socket) do
    expanded = if socket.assigns.expanded == row, do: nil, else: row
    {:noreply, socket |> assign(:expanded, expanded) |> derive()}
  end

  defp pause(%{assigns: %{paused: true}} = socket), do: socket

  defp pause(socket) do
    %{messages: messages, topics: topics} = socket.assigns
    assign(socket, paused: true, frozen: %{messages: messages, topics: topics, at: now(socket)})
  end

  defp clamp_bar(bar), do: bar |> max(0) |> min(@histogram_s - 1)

  defp clear_frozen(%{assigns: %{frozen: nil}} = socket), do: socket

  defp clear_frozen(socket),
    do: assign(socket, :frozen, %{messages: [], topics: %{}, at: now(socket)})

  attr(:facet, :atom, required: true)
  attr(:value, :string, required: true)

  defp swatch(%{facet: :source} = assigns) do
    ~H"""
    <span class="bb-event-swatch bb-event-swatch-neutral"></span>
    """
  end

  defp swatch(assigns) do
    ~H"""
    <span class="bb-event-swatch" style={"--bb-event-hue: #{hue(@value)}"}></span>
    """
  end

  # A hash scatters hues unevenly, so a handful of types can all land on one
  # colour. Spreading the common ones by hand keeps the chart's stacks apart.
  defp hue("Command." <> _command), do: 265
  defp hue(value) when is_map_key(@type_hues, value), do: Map.fetch!(@type_hues, value)
  defp hue(value), do: :erlang.phash2(value, 360)

  attr(:message, :map, required: true)
  attr(:note, :any, default: nil)
  attr(:members, :list, default: [])

  defp fields(assigns) do
    ~H"""
    <div class="bb-event-payload" data-role="event-fields">
      <span class="bb-event-full-type">{@message.type}<span :if={@note}> · {@note}</span></span>
      <dl class="bb-event-fields">
        <div :for={field <- @message.fields} class="bb-event-field">
          <dt class="bb-event-field-name">{field.name}</dt>
          <dd class="bb-event-field-value">{field.value}</dd>
        </div>
      </dl>
      <ol :if={length(@members) > 1} class="bb-event-members" data-role="group-members">
        <li :for={member <- @members}>
          <span class="bb-muted">{member.timestamp}</span>
          <span>{member.summary}</span>
        </li>
      </ol>
    </div>
    """
  end

  defp wanted?(_path, nil), do: true
  defp wanted?([source | _path], filter), do: source in filter
  defp wanted?([], _filter), do: false

  defp now(%{assigns: %{clock: {module, function, args}}}), do: apply(module, function, args)

  defp receive_message(socket, path, message, now) do
    if debounced?(path, message, socket.assigns.last_seen, socket.assigns.debounce_window_ms, now) do
      hold_trailing(socket, path, message, now)
    else
      accept_message(socket, path, message, now)
    end
  end

  defp accept_message(socket, path, message, now) do
    socket
    |> assign(
      pending: [format_message(path, message, now) | socket.assigns.pending],
      last_seen: Map.put(socket.assigns.last_seen, debounce_key(path, message), now)
    )
    |> count_new()
    |> schedule_flush()
  end

  defp count_new(%{assigns: %{paused: true, new_count: count}} = socket),
    do: assign(socket, :new_count, count + 1)

  defp count_new(socket), do: socket

  # Dropping every repeat inside the window would leave the stream showing the
  # first of a burst rather than where it ended (a slider dragged across a
  # parameter's range would show only its first step). The newest repeat is
  # kept instead and shown when the window closes, so a continuous stream still
  # shows about one message per window and a burst ends on its last value.
  defp hold_trailing(socket, path, message, now) do
    key = debounce_key(path, message)
    trailing = socket.assigns.trailing

    unless Map.has_key?(trailing, key) do
      elapsed = now - Map.fetch!(socket.assigns.last_seen, key)

      Phoenix.LiveView.send_update_after(
        __MODULE__,
        [id: socket.assigns.id, event: {:trailing, key}],
        max(socket.assigns.debounce_window_ms - elapsed, 0)
      )
    end

    assign(socket, :trailing, Map.put(trailing, key, {path, message}))
  end

  defp debounce_key(path, message), do: {path, message.payload.__struct__}

  defp debounced?(path, message, last_seen, window_ms, now) do
    case Map.get(last_seen, debounce_key(path, message)) do
      nil -> false
      last -> now - last < window_ms
    end
  end

  defp schedule_flush(%{assigns: %{flush_scheduled: true}} = socket), do: socket

  defp schedule_flush(socket) do
    Phoenix.LiveView.send_update_after(
      __MODULE__,
      [id: socket.assigns.id, event: :flush],
      socket.assigns.flush_interval_ms
    )

    assign(socket, :flush_scheduled, true)
  end

  # Rates and ages move on while nothing arrives, so the view is redrawn on a
  # timer for as long as there is anything to show.
  defp schedule_refresh(%{assigns: %{refresh_scheduled: true}} = socket), do: socket
  defp schedule_refresh(%{assigns: %{paused: true}} = socket), do: socket
  defp schedule_refresh(%{assigns: %{topics: topics}} = socket) when topics == %{}, do: socket

  defp schedule_refresh(socket) do
    Phoenix.LiveView.send_update_after(
      __MODULE__,
      [id: socket.assigns.id, event: :refresh],
      socket.assigns.refresh_interval_ms
    )

    assign(socket, :refresh_scheduled, true)
  end

  # Rates are counted per second of arrival, before debouncing, so they
  # reflect what the robot publishes rather than what the stream shows. The
  # second in progress is only part counted, so rates and charts stop at the
  # last whole one; a bar for it would read low and jump up a tick later.
  defp record_topic(socket, path, message, now) do
    key = format_path(path)
    second = div(now, 1000)
    topics = socket.assigns.topics

    topic =
      topics
      |> Map.get(key, %{first_at: now, buckets: %{}})
      |> Map.update!(:buckets, &count_second(&1, second))
      |> Map.merge(%{last_at: now, latest: {path, message}})

    assign(socket, :topics, topics |> Map.put(key, topic) |> cap_topics())
  end

  defp count_second(buckets, second) when is_map_key(buckets, second),
    do: Map.update!(buckets, second, &(&1 + 1))

  defp count_second(buckets, second) do
    buckets
    |> Map.reject(fn {bucket, _count} -> bucket < second - @histogram_s end)
    |> Map.put(second, 1)
  end

  defp cap_topics(topics) when map_size(topics) <= @max_topics, do: topics

  defp cap_topics(topics) do
    {stalest, _topic} = Enum.min_by(topics, fn {_key, topic} -> topic.last_at end)
    Map.delete(topics, stalest)
  end

  defp prune(socket, now) do
    messages =
      socket.assigns.messages
      |> Enum.take_while(&(now - &1.at < @retention_ms))
      |> Enum.take(@max_messages)

    assign(socket, :messages, messages)
  end

  defp derive_unless_paused(%{assigns: %{paused: true}} = socket), do: socket
  defp derive_unless_paused(socket), do: derive(socket)

  defp derive(socket) do
    %{messages: messages, topics: topics, at: now} = displayed(socket)
    %{facet_filters: facet_filters, query: query, selection: selection} = socket.assigns
    query = query |> String.trim() |> String.downcase()

    shown =
      Enum.filter(messages, &(shown?(&1, facet_filters, query) and in_selection?(&1, selection)))

    topic_rows = topic_rows(topics, facet_filters, query, now)
    histogram = histogram(topic_rows, socket.assigns.stack_by, last_whole_second(now), selection)
    topic_rows = published_in_selection(topic_rows, selection)
    stream_rows = stream_rows(shown, socket.assigns.group)
    rows = if socket.assigns.view == :topics, do: topic_rows, else: stream_rows

    assign(socket,
      facets: facets(messages, facet_filters, query, selection),
      histogram: histogram,
      filtered?: facet_filters != @no_facet_filters or query != "",
      shown_count: length(shown),
      topic_rows: topic_rows,
      stream_rows: stream_rows,
      empty?: rows == []
    )
  end

  defp displayed(%{assigns: %{frozen: nil, messages: messages, topics: topics}} = socket),
    do: %{messages: messages, topics: topics, at: now(socket)}

  defp displayed(%{assigns: %{frozen: frozen}}), do: frozen

  defp facets(messages, facet_filters, query, selection) do
    for {facet, label} <- @facets do
      states = Map.fetch!(facet_filters, facet)

      counts =
        messages
        |> Enum.filter(
          &(shown?(&1, facet_filters, query, facet) and in_selection?(&1, selection))
        )
        |> Enum.frequencies_by(&facet_value(&1, facet))

      values =
        states
        |> Map.new(fn {value, _state} -> {value, 0} end)
        |> Map.merge(Map.new(messages, &{facet_value(&1, facet), 0}))
        |> Map.merge(counts)
        |> Enum.sort_by(fn {value, count} -> {-count, value} end)
        |> Enum.map(fn {value, count} -> %{value: value, count: count, state: states[value]} end)

      %{facet: facet, label: label, values: values}
    end
  end

  defp shown?(message, facet_filters, query, skip \\ nil) do
    Enum.all?(facet_filters, fn {facet, states} ->
      facet == skip or passes_facet?(states, facet_value(message, facet))
    end) and (query == "" or String.contains?(message.search, query))
  end

  defp in_selection?(_message, nil), do: true
  defp in_selection?(message, {first, last}), do: div(message.at, 1000) in first..last

  defp facet_value(message, :type), do: message.short_type
  defp facet_value(message, facet), do: Map.fetch!(message, facet)

  defp passes_facet?(states, value) do
    case Map.get(states, value) do
      :hide -> false
      :only -> true
      nil -> not Enum.any?(states, fn {_value, state} -> state == :only end)
    end
  end

  defp topic_rows(topics, facet_filters, query, now) do
    topics
    |> Enum.sort_by(fn {key, _topic} -> key end)
    |> Enum.map(fn {key, %{latest: {path, message}} = topic} ->
      %{
        key: key,
        row_key: "topic:" <> key,
        message: format_message(path, message, topic.last_at),
        rate: format_rate(topic, now),
        spark: rate_spark(topic.buckets, last_whole_second(now)),
        buckets: topic.buckets,
        last: format_age(now - topic.last_at),
        active?: now - topic.last_at < @active_ms
      }
    end)
    |> Enum.filter(&shown?(&1.message, facet_filters, query))
  end

  defp last_whole_second(now), do: div(now, 1000) - 1

  # The second a topic was first seen is only part counted too, so the rate
  # starts from the one after it.
  defp format_rate(topic, now) do
    newest = last_whole_second(now)
    oldest = max(div(topic.first_at, 1000) + 1, newest - @rate_window_s + 1)
    format_rate(topic.buckets, oldest, newest)
  end

  defp format_rate(_buckets, oldest, newest) when oldest > newest, do: "—"

  defp format_rate(buckets, oldest, newest) do
    count =
      for second <- oldest..newest, reduce: 0, do: (sum -> sum + Map.get(buckets, second, 0))

    # Rounded before choosing a format, so 9.97 is "10/s" rather than "10.0/s".
    case Float.round(count / (newest - oldest + 1), 1) do
      rate when rate == 0 -> "—"
      rate when rate < 10 -> "#{:erlang.float_to_binary(rate, decimals: 1)}/s"
      rate -> "#{round(rate)}/s"
    end
  end

  defp rate_spark(buckets, newest) do
    counts = for second <- (newest - @rate_window_s + 1)..newest, do: Map.get(buckets, second, 0)
    tallest = Enum.max([1 | counts])
    Enum.map(counts, &(&1 * 100 / tallest))
  end

  defp published_in_selection(rows, nil), do: rows

  defp published_in_selection(rows, {first, last}) do
    Enum.filter(rows, fn row ->
      Enum.any?(row.buckets, fn {second, _count} -> second in first..last end)
    end)
  end

  defp histogram(rows, stack_by, newest, selection) do
    oldest = newest - @histogram_s + 1

    counts =
      for row <- rows,
          {second, count} <- row.buckets,
          second >= oldest and second <= newest,
          reduce: %{} do
        counts -> Map.update(counts, {second, category(row, stack_by)}, count, &(&1 + count))
      end

    categories =
      counts
      |> Map.keys()
      |> Enum.map(fn {_second, category} -> category end)
      |> Enum.uniq()
      |> Enum.sort()

    totals =
      Enum.reduce(counts, %{}, fn {{second, _category}, count}, totals ->
        Map.update(totals, second, count, &(&1 + count))
      end)

    tallest = totals |> Map.values() |> Enum.max(fn -> 0 end) |> max(1)
    total = totals |> Map.values() |> Enum.sum()

    recent =
      for {second, count} <- totals, second > newest - 5, reduce: 0, do: (sum -> sum + count)

    %{
      caption: "#{round(recent / 5)} msg/s now · #{total} in the last minute",
      legend: Enum.take(categories, 12),
      selection: selection_box(selection, oldest, totals),
      bars:
        for second <- oldest..newest do
          bar_total = Map.get(totals, second, 0)

          %{
            total: bar_total,
            title: "#{newest + 1 - second} s ago · #{bar_total} msg",
            selected?: selected?(second, selection),
            segments:
              for category <- categories,
                  count = Map.get(counts, {second, category}, 0),
                  count > 0 do
                %{category: category, percent: count * 100 / tallest}
              end
          }
        end
    }
  end

  defp category(row, :type), do: row.message.short_type
  defp category(row, :topic), do: row.key

  defp selected?(_second, nil), do: true
  defp selected?(second, {first, last}), do: second in first..last

  defp selection_box(nil, _oldest, _totals), do: nil

  defp selection_box({first, last}, oldest, totals) do
    count = for {second, n} <- totals, second in first..last, reduce: 0, do: (sum -> sum + n)

    %{
      left: (first - oldest) * 100 / @histogram_s,
      width: (last - first + 1) * 100 / @histogram_s,
      text: "#{selection_age(oldest, first, last)} · #{count} msg"
    }
  end

  defp selection_age(oldest, first, last) do
    newest = oldest + @histogram_s - 1
    "−#{newest - first + 1} s to #{selection_end(newest - last)}"
  end

  defp selection_end(0), do: "now"
  defp selection_end(seconds), do: "−#{seconds} s"

  defp format_age(ms) when ms < 10_000, do: "#{:erlang.float_to_binary(ms / 1000, decimals: 1)} s"
  defp format_age(ms) when ms < 60_000, do: "#{div(ms, 1000)} s"
  defp format_age(ms), do: "#{div(ms, 60_000)} min"

  defp stream_rows(shown, group) do
    shown
    |> Stream.chunk_by(&if(group, do: {&1.path, &1.second}, else: &1.id))
    |> Enum.take(@max_rows)
    |> Enum.map(fn [newest | _older] = members ->
      %{
        row_key: "message:#{newest.id}",
        message: newest,
        count: length(members),
        members: members
      }
    end)
  end

  defp count_text(1), do: "1 message"
  defp count_text(count), do: "#{count} messages"

  defp new_count_text(count) when count > 999, do: "999+ new"
  defp new_count_text(count), do: "#{count} new"

  defp format_message(path, message, at) do
    timestamp_str =
      message.wall_time
      |> DateTime.from_unix!(:nanosecond)
      |> Calendar.strftime("%H:%M:%S.%f")
      |> String.slice(0, 12)

    payload_struct = message.payload
    type_name = payload_struct.__struct__ |> Module.split() |> Enum.join(".")
    short_type = short_type_name(payload_struct.__struct__)
    path_str = format_path(path)
    fields = format_payload_fields(payload_struct)
    summary = format_payload_summary(payload_struct, fields)

    %{
      id: System.unique_integer([:positive, :monotonic]),
      at: at,
      second: div(message.wall_time, 1_000_000_000),
      timestamp: timestamp_str,
      path: path_str,
      source: path |> Enum.take(1) |> format_path(),
      topic: path_str,
      type: type_name,
      short_type: short_type,
      summary: summary,
      fields: fields,
      search:
        [path_str, short_type, summary | Enum.map(fields, & &1.value)]
        |> Enum.reject(&is_nil/1)
        |> Enum.join(" ")
        |> String.downcase()
    }
  end

  defp format_path(path) do
    Enum.map_join(path, ".", &format_path_element/1)
  end

  defp format_path_element(atom) when is_atom(atom), do: Atom.to_string(atom)
  defp format_path_element(ref) when is_reference(ref), do: inspect(ref)
  defp format_path_element(other), do: inspect(other)

  defp short_type_name(module) do
    module
    |> Module.split()
    |> Enum.take(-2)
    |> Enum.join(".")
  end

  defp format_payload_summary(payload, fields) do
    case payload do
      %BB.Message.Sensor.JointState{names: names} ->
        "#{length(names)} joint(s)"

      %BB.Message.Actuator.Command.Position{position: pos} ->
        format_value(pos)

      %BB.StateMachine.Transition{from: from, to: to} ->
        "#{from} → #{to}"

      %BB.Parameter.Changed{old_value: nil, new_value: new} ->
        format_value(new)

      %BB.Parameter.Changed{old_value: old, new_value: new} ->
        "#{format_value(old)} → #{format_value(new)}"

      _ ->
        summarise_fields(fields)
    end
  end

  defp summarise_fields(fields) do
    fields
    |> Enum.take(@summary_fields)
    |> Enum.map_join(" · ", fn %{name: name, value: value} ->
      "#{name} #{truncate(value, @summary_value_length)}"
    end)
  end

  defp truncate(text, length) do
    if String.length(text) > length, do: String.slice(text, 0, length) <> "…", else: text
  end

  defp format_payload_fields(payload) do
    payload
    |> Map.from_struct()
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Enum.map(fn {key, value} ->
      %{
        name: Atom.to_string(key),
        value: format_value(value)
      }
    end)
  end

  defp format_value([]), do: "[]"

  defp format_value(value) when is_list(value) do
    cond do
      Enum.all?(value, &is_number/1) ->
        values = Enum.map_join(value, ", ", &format_number/1)
        "[#{values}]"

      Enum.all?(value, &is_atom/1) ->
        values = Enum.map_join(value, ", ", &Atom.to_string/1)
        "[#{values}]"

      true ->
        inspect(value, limit: 10)
    end
  end

  defp format_value(value) when is_float(value), do: format_number(value)
  defp format_value(value) when is_integer(value), do: Integer.to_string(value)
  defp format_value(value) when is_atom(value), do: Atom.to_string(value)
  # Payloads can carry raw bytes (an image's pixel data, say). Rendered as-is
  # they bloat the diff, and invalid UTF-8 makes the socket's JSON encoding
  # raise, so only short printable text is shown verbatim.
  defp format_value(value) when is_binary(value) and byte_size(value) <= @max_string_bytes do
    if String.printable?(value), do: value, else: byte_summary(value)
  end

  defp format_value(value) when is_binary(value) do
    prefix = value |> binary_part(0, @max_string_bytes) |> valid_utf8_prefix()

    if String.printable?(prefix), do: prefix <> "…", else: byte_summary(value)
  end

  defp format_value(value), do: inspect(value, limit: 10)

  defp byte_summary(value), do: "<<#{byte_size(value)} bytes>>"

  # Cutting at a byte offset can split a multi-byte character; drop the
  # partial one rather than calling the whole string binary.
  defp valid_utf8_prefix(bytes) do
    case :unicode.characters_to_binary(bytes) do
      {:incomplete, valid, _rest} -> valid
      valid when is_binary(valid) -> valid
      {:error, _valid, _rest} -> bytes
    end
  end

  defp format_number(n) when is_float(n), do: :erlang.float_to_binary(n, decimals: 3)
  defp format_number(n), do: Integer.to_string(n)
end
