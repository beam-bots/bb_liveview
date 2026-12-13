# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.EventStreamHostLive do
  @moduledoc false

  # Minimal LiveView used in tests to host `EventStream` in isolation.
  #
  # The session's `"clock"`, `"debounce_window_ms"`, `"filter"`,
  # `"flush_interval_ms"` and `"refresh_interval_ms"` are passed to the
  # component as assigns; any left out take the component's defaults. The
  # session can't carry functions, so a clock is given as an MFA, for instance
  # `{Agent, :get, [agent, Function, :identity, []]}`.
  #
  # Messages are injected by sending `{:inject, path, message}` to the LiveView
  # process; the LiveView forwards them to the component as a `:new_message`
  # event, matching what `DashboardLive` does at runtime. Sending `:flush` or
  # `:refresh` forwards the event of that name, the same ones the component
  # schedules for itself, so a test needn't wait for an interval. Sending
  # `{:trailing, key}` likewise closes a debounce window by hand, delivering the
  # repeat the component held back for that key.

  use Phoenix.LiveView

  alias BB.LiveView.Components.EventStream

  @options %{
    "clock" => :clock,
    "debounce_window_ms" => :debounce_window_ms,
    "filter" => :filter,
    "flush_interval_ms" => :flush_interval_ms,
    "refresh_interval_ms" => :refresh_interval_ms
  }

  @impl Phoenix.LiveView
  def mount(_params, session, socket) do
    options = for {key, value} <- session, Map.has_key?(@options, key), do: {@options[key], value}

    {:ok, assign(socket, :options, options)}
  end

  @impl Phoenix.LiveView
  def handle_info({:inject, path, message}, socket) do
    send_update(EventStream, id: "event_stream", event: {:new_message, path, message})
    {:noreply, socket}
  end

  def handle_info(event, socket) when event in [:flush, :refresh] do
    send_update(EventStream, id: "event_stream", event: event)
    {:noreply, socket}
  end

  def handle_info({:trailing, key}, socket) do
    send_update(EventStream, id: "event_stream", event: {:trailing, key})
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.live_component module={EventStream} id="event_stream" {@options} />
    """
  end
end
