# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.EventStreamViewTest do
  @moduledoc """
  Tests for what `EventStream` shows: the `filter` assign, the facets, search,
  the topics and stream views, and how long messages are kept.

  Messages are flushed by hand, and the component reads the time from an
  agent the test moves forward, so rates and ages are exact.
  """

  use BB.LiveView.ConnCase

  import Phoenix.LiveViewTest

  alias BB.LiveView.EventStreamHostLive
  alias BB.Message
  alias BB.Message.Sensor.BatteryState
  alias BB.Message.Sensor.JointState

  @longer_than_any_test :timer.hours(1)
  @wall_second 1_800_000_000

  setup do
    {:ok, clock: start_supervised!({Agent, fn -> 0 end})}
  end

  defp mount_host(conn, clock, opts \\ %{}) do
    session =
      Map.merge(
        %{
          "clock" => {Agent, :get, [clock, Function, :identity, []]},
          "flush_interval_ms" => @longer_than_any_test,
          "debounce_window_ms" => 0,
          "refresh_interval_ms" => @longer_than_any_test
        },
        opts
      )

    {:ok, view, _html} = live_isolated(conn, EventStreamHostLive, session: session)
    view
  end

  defp message(payload, offset_ms \\ 0) do
    %Message{
      wall_time: @wall_second * 1_000_000_000 + offset_ms * 1_000_000,
      payload: payload
    }
  end

  defp joints(offset_ms \\ 0),
    do:
      message(
        %JointState{names: [:j], positions: [0.0], velocities: [], efforts: []},
        offset_ms
      )

  defp battery, do: message(%BatteryState{voltage: 12.0})

  defp transition, do: message(%BB.StateMachine.Transition{from: :disarmed, to: :idle})

  # The host hands each message to the component with a `send_update` to
  # itself, which queues behind the render's own sync with the view, so the
  # second render is the first to see it.
  defp deliver(view, path, message) do
    send(view.pid, {:inject, path, message})
    render(view)
    render(view)
  end

  defp flush(view) do
    send(view.pid, :flush)
    render(view)
    render(view)
  end

  defp refresh(view) do
    send(view.pid, :refresh)
    render(view)
    render(view)
  end

  defp advance(clock, ms), do: Agent.update(clock, &(&1 + ms))

  defp text(view, selector) do
    view
    |> render()
    |> Floki.parse_document!()
    |> Floki.find(selector)
    |> Floki.text()
    |> String.trim()
  end

  defp texts(view, selector) do
    view
    |> render()
    |> Floki.parse_document!()
    |> Floki.find(selector)
    |> Enum.map(&(&1 |> Floki.text() |> String.trim()))
  end

  defp count(view), do: text(view, "[data-role=event-count]")

  defp facet_values(view, facet),
    do: texts(view, "[data-facet=#{facet}] [data-role=facet-value] .bb-event-facet-name")

  defp click_facet(view, facet, value, mode) do
    view
    |> element("[data-facet=#{facet}] [data-value='#{value}'] button[phx-value-mode=#{mode}]")
    |> render_click()
  end

  defp deliver_mixture(view) do
    deliver(view, [:sensor, :left_wheel, :position], joints())
    deliver(view, [:sensor, :right_wheel], joints())
    deliver(view, [:sensor, :battery], battery())
    deliver(view, [:state_machine], transition())
    flush(view)
  end

  describe "the filter assign" do
    test "keeps only messages whose path starts with one of its atoms",
         %{conn: conn, clock: clock} do
      view = mount_host(conn, clock, %{"filter" => [:state_machine]})

      deliver_mixture(view)

      assert count(view) == "1 message"
      assert texts(view, "[data-role=event-row] .bb-event-path") == ["state_machine"]
    end

    test "shows everything when nil", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)

      deliver_mixture(view)

      assert count(view) == "4 messages"
    end
  end

  describe "facets" do
    test "list each source, message type and topic with its count",
         %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)

      deliver_mixture(view)

      assert facet_values(view, :source) == ["sensor", "state_machine"]

      assert facet_values(view, :type) == [
               "Sensor.JointState",
               "Sensor.BatteryState",
               "StateMachine.Transition"
             ]

      assert facet_values(view, :topic) == [
               "sensor.battery",
               "sensor.left_wheel.position",
               "sensor.right_wheel",
               "state_machine"
             ]

      assert texts(view, "[data-facet=source] .bb-event-facet-count") == ["3", "1"]
    end

    test "show only a value when it is clicked, and everything when clicked again",
         %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver_mixture(view)

      click_facet(view, :type, "Sensor.JointState", :only)

      assert count(view) == "2 messages"

      assert texts(view, "[data-role=event-row] .bb-event-path") == [
               "sensor.left_wheel.position",
               "sensor.right_wheel"
             ]

      click_facet(view, :type, "Sensor.JointState", :only)

      assert count(view) == "4 messages"
    end

    # The browser sends a clicked button's own `value` over any `phx-value-value`
    # (an empty string when it has none); `render_click` doesn't, so the value
    # has to be checked where the browser reads it.
    test "carry their value as the buttons' own value", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver_mixture(view)

      values =
        view
        |> render()
        |> Floki.parse_document!()
        |> Floki.find("[data-facet=type] [data-value='Sensor.JointState'] button")
        |> Enum.map(&Floki.attribute(&1, "value"))

      assert values == [["Sensor.JointState"], ["Sensor.JointState"]]
    end

    test "hide a value", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver_mixture(view)

      click_facet(view, :source, "sensor", :hide)

      assert count(view) == "1 message"
      assert has_element?(view, "[data-facet=source] [data-value=sensor][data-state=hide]")
    end

    test "are cleared together with the search", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver_mixture(view)

      click_facet(view, :source, "sensor", :hide)
      view |> element("form.bb-event-search") |> render_change(%{query: "idle"})

      view |> element("[data-role=clear-filters]") |> render_click()

      assert count(view) == "4 messages"
      refute has_element?(view, "[data-role=clear-filters]")
    end

    test "say when nothing matches", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver_mixture(view)

      view |> element("form.bb-event-search") |> render_change(%{query: "nothing like it"})

      assert text(view, ".bb-empty-state-message") == "Nothing matches these filters."
    end
  end

  describe "search" do
    test "matches path, type and content", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver_mixture(view)

      for {query, expected} <- [
            {"LEFT_WHEEL", "1 message"},
            {"batterystate", "1 message"},
            {"idle", "1 message"},
            {"sensor", "3 messages"}
          ] do
        view |> element("form.bb-event-search") |> render_change(%{query: query})
        assert count(view) == expected, "searching for #{query}"
      end
    end
  end

  describe "topics view" do
    test "shows each topic's type, rate, age and latest summary",
         %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)

      for _ <- 1..4 do
        deliver(view, [:sensor, :right_wheel], joints())
        advance(clock, 1000)
      end

      refresh(view)

      assert texts(view, "[data-topic='sensor.right_wheel'] .bb-event-row-button > span") == [
               "sensor.right_wheel",
               "Sensor.JointState",
               "1.0/s",
               "1.0 s",
               "1 joint(s)"
             ]

      assert has_element?(view, "[data-topic='sensor.right_wheel'] .bb-event-dot-active")
    end

    test "gives an estimator under a camera a row of its own", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)

      deliver(view, [:sensor, :navcam], battery())
      deliver(view, [:sensor, :navcam, :terrain], joints())
      flush(view)

      assert has_element?(view, "[data-topic='sensor.navcam']", "Sensor.BatteryState")
      assert has_element?(view, "[data-topic='sensor.navcam.terrain']", "Sensor.JointState")
    end

    test "counts every message for the rate, debounced or not", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock, %{"debounce_window_ms" => @longer_than_any_test})
      deliver(view, [:sensor, :battery], battery())
      advance(clock, 1000)

      for _ <- 1..10 do
        deliver(view, [:sensor, :battery], battery())
        advance(clock, 100)
      end

      flush(view)

      assert count(view) == "1 message"
      assert text(view, "[data-topic='sensor.battery'] .bb-event-col-rate") == "10/s"
    end

    test "rounds a rate just under ten up to a whole number", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock, %{"debounce_window_ms" => @longer_than_any_test})
      deliver(view, [:sensor, :battery], battery())

      for second <- 1..30 do
        advance(clock, 1000)

        for _ <- 1..if(second == 30, do: 9, else: 10),
            do: deliver(view, [:sensor, :battery], battery())
      end

      advance(clock, 1000)
      refresh(view)

      assert text(view, "[data-topic='sensor.battery'] .bb-event-col-rate") == "10/s"
    end

    test "ages a quiet topic on refresh", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver(view, [:sensor, :battery], battery())
      refresh(view)

      advance(clock, 45_000)
      refresh(view)

      assert text(view, "[data-topic='sensor.battery'] .bb-event-col-last") == "45 s"
      assert text(view, "[data-topic='sensor.battery'] .bb-event-col-rate") == "—"
      refute has_element?(view, "[data-topic='sensor.battery'] .bb-event-dot-active")
    end

    test "expands a row to show its latest message's fields", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver(view, [:sensor, :battery], battery())
      refresh(view)

      view |> element("[data-topic='sensor.battery'] button") |> render_click()

      assert text(view, "[data-role=event-fields] .bb-event-full-type") =~
               "BB.Message.Sensor.BatteryState"

      assert "voltage" in texts(view, "[data-role=event-fields] .bb-event-field-name")

      view |> element("[data-topic='sensor.battery'] button") |> render_click()

      refute has_element?(view, "[data-role=event-fields]")
    end
  end

  describe "stream view" do
    setup %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      view |> element("[data-role=event-view]", "Stream") |> render_click()
      {:ok, view: view}
    end

    test "groups consecutive messages on one path within a second", %{view: view} do
      deliver(view, [:sensor, :imu], joints(100))
      deliver(view, [:sensor, :imu], joints(200))
      deliver(view, [:sensor, :imu], joints(1100))
      deliver(view, [:sensor, :battery], battery())
      flush(view)

      assert texts(view, "[data-role=event-row] .bb-event-path") == [
               "sensor.battery",
               "sensor.imu",
               "sensor.imu"
             ]

      assert texts(view, "[data-role=group-count]") == ["×2"]

      view |> element("[data-role=toggle-group]") |> render_click()

      assert length(texts(view, "[data-role=event-row]")) == 4
      refute has_element?(view, "[data-role=group-count]")
    end

    test "lists a group's members when expanded", %{view: view} do
      deliver(view, [:sensor, :imu], joints(100))
      deliver(view, [:sensor, :imu], joints(200))
      flush(view)

      view |> element("[data-role=event-row] button") |> render_click()

      assert text(view, "[data-role=event-fields] .bb-event-full-type") =~ "latest of 2"
      assert length(texts(view, "[data-role=group-members] li")) == 2
    end
  end

  describe "retention" do
    test "drops messages older than a minute", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver(view, [:sensor, :battery], battery())
      flush(view)
      assert count(view) == "1 message"

      advance(clock, 60_000)
      refresh(view)

      assert count(view) == "0 messages"
    end

    test "keeps at most a thousand messages", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)

      for _ <- 1..1001, do: send(view.pid, {:inject, [:sensor, :battery], battery()})
      flush(view)

      assert count(view) == "1000 messages"
    end
  end

  describe "messages per second" do
    defp bar_totals(view) do
      view
      |> render()
      |> Floki.parse_document!()
      |> Floki.find("[data-role=histogram-bar]")
      |> Enum.map(fn bar ->
        bar |> Floki.attribute("data-total") |> hd() |> String.to_integer()
      end)
    end

    defp select_window(view, from, to) do
      view
      |> element("[data-role=histogram-chart]")
      |> render_hook("select_window", %{"from" => from, "to" => to})
    end

    test "has a bar for each second of the last minute, newest last", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)

      deliver(view, [:sensor, :battery], battery())
      advance(clock, 1000)
      deliver(view, [:sensor, :battery], battery())
      deliver(view, [:sensor, :battery], battery())
      advance(clock, 1000)
      refresh(view)

      totals = bar_totals(view)
      assert length(totals) == 60
      assert Enum.take(totals, -2) == [1, 2]
      assert text(view, "[data-role=histogram-caption]") == "1 msg/s now · 3 in the last minute"
    end

    test "leaves out the second still in progress", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      advance(clock, 500)
      deliver(view, [:sensor, :battery], battery())
      refresh(view)

      assert Enum.sum(bar_totals(view)) == 0

      advance(clock, 500)
      refresh(view)

      assert List.last(bar_totals(view)) == 1
    end

    test "counts every message, debounced or not", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock, %{"debounce_window_ms" => @longer_than_any_test})

      for _ <- 1..10, do: deliver(view, [:sensor, :battery], battery())
      advance(clock, 1000)
      flush(view)

      assert count(view) == "1 message"
      assert List.last(bar_totals(view)) == 10
    end

    test "stacks by message type, or by topic", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver_mixture(view)
      advance(clock, 1000)
      refresh(view)

      assert texts(view, "[data-role=histogram-legend]") == [
               "Sensor.BatteryState",
               "Sensor.JointState",
               "StateMachine.Transition"
             ]

      view |> element("[data-role=histogram-stack][phx-value-by=topic]") |> render_click()

      assert texts(view, "[data-role=histogram-legend]") == [
               "sensor.battery",
               "sensor.left_wheel.position",
               "sensor.right_wheel",
               "state_machine"
             ]
    end

    test "counts only what the filters show", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver_mixture(view)
      advance(clock, 1000)
      refresh(view)

      click_facet(view, "type", "Sensor.JointState", "hide")

      assert List.last(bar_totals(view)) == 2
    end

    test "selecting a window pauses and narrows both views to it", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)

      deliver(view, [:sensor, :battery], battery())
      flush(view)
      advance(clock, 10_000)
      deliver(view, [:sensor, :right_wheel], joints())
      flush(view)

      select_window(view, 50, 50)

      assert text(view, "[data-role=toggle-pause]") == "Resume"
      assert text(view, "[data-role=selection-text]") == "−10 s to −9 s · 1 msg"
      assert texts(view, "[data-role=event-row] .bb-event-path") == ["sensor.battery"]
      assert count(view) == "1 message"

      view |> element("[data-role=event-view][phx-value-view=stream]") |> render_click()
      assert texts(view, "[data-role=event-row] .bb-event-path") == ["sensor.battery"]
    end

    test "dragging back across the chart selects the same window", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver(view, [:sensor, :battery], battery())
      advance(clock, 1000)
      flush(view)

      select_window(view, 59, 50)

      assert text(view, "[data-role=selection-text]") == "−10 s to now · 1 msg"
    end

    test "clearing the selection stays paused; resuming clears it", %{conn: conn, clock: clock} do
      view = mount_host(conn, clock)
      deliver_mixture(view)

      select_window(view, 59, 59)
      view |> element("[data-role=clear-selection]") |> render_click()

      refute has_element?(view, "[data-role=histogram-selection]")
      assert text(view, "[data-role=toggle-pause]") == "Resume"

      select_window(view, 59, 59)
      view |> element("[data-role=toggle-pause]") |> render_click()

      refute has_element?(view, "[data-role=histogram-selection]")
    end
  end

  test "each topic's rate has a bar for each of the last 30 seconds", %{conn: conn, clock: clock} do
    view = mount_host(conn, clock)

    deliver(view, [:sensor, :battery], battery())
    deliver(view, [:sensor, :battery], battery())
    advance(clock, 1000)
    deliver(view, [:sensor, :battery], battery())
    advance(clock, 1000)
    refresh(view)

    heights =
      view
      |> render()
      |> Floki.parse_document!()
      |> Floki.find("[data-topic='sensor.battery'] [data-role=rate-spark] span")
      |> Enum.map(fn span -> span |> Floki.attribute("style") |> hd() end)

    assert length(heights) == 30
    assert Enum.take(heights, -2) == ["height: 100.0%", "height: 50.0%"]
  end

  test "clear empties both views", %{conn: conn, clock: clock} do
    view = mount_host(conn, clock)
    deliver_mixture(view)

    view |> element("[data-role=clear-messages]") |> render_click()

    assert count(view) == "0 messages"
    refute has_element?(view, "[data-role=event-row]")
    assert text(view, ".bb-empty-state-message") == "Waiting for messages..."
  end
end
