# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.EventStreamThrottleTest do
  @moduledoc """
  Tests for `EventStream`'s debounce + flush behaviour.

  Uses a tiny host LiveView (`BB.LiveView.EventStreamHostLive`) so the
  component can be mounted in isolation. The flush interval and debounce
  window default to far beyond the length of a test, and the test flushes by
  sending the host `:flush`, so no outcome depends on a timer. The component
  reads the time from an agent the test moves forward by hand.
  """

  use BB.LiveView.ConnCase

  import Phoenix.LiveViewTest

  alias BB.LiveView.Components.EventStream
  alias BB.LiveView.EventStreamHostLive
  alias BB.Message
  alias BB.Message.Sensor.BatteryState
  alias BB.Message.Sensor.JointState

  @longer_than_any_test :timer.hours(1)
  @debounce_window_ms 100

  setup do
    {:ok, clock: start_supervised!({Agent, fn -> 0 end})}
  end

  defp mount_host(conn, clock, opts \\ %{}) do
    session =
      Map.merge(
        %{
          "clock" => {Agent, :get, [clock, Function, :identity, []]},
          "flush_interval_ms" => @longer_than_any_test,
          "debounce_window_ms" => @longer_than_any_test,
          "refresh_interval_ms" => @longer_than_any_test
        },
        opts
      )

    live_isolated(conn, EventStreamHostLive, session: session)
  end

  defp joint_state_message(position \\ 0.0) do
    %Message{
      wall_time: System.os_time(:nanosecond),
      payload: %JointState{names: [:joint1], positions: [position], velocities: [], efforts: []}
    }
  end

  defp battery_state_message do
    %Message{
      wall_time: System.os_time(:nanosecond),
      payload: %BatteryState{voltage: 12.0}
    }
  end

  defp inject(view, path, message), do: send(view.pid, {:inject, path, message})

  defp flush_now(view), do: send(view.pid, :flush)

  # What the component's own debounce timer delivers when a window closes.
  defp close_window(view, path, payload_module),
    do: send(view.pid, {:trailing, {path, payload_module}})

  # The host hands each message to the component with a `send_update` to
  # itself, which queues behind the render's own sync with the view. A second
  # render is the first to see the component updated.
  defp render_after_update(view) do
    render(view)
    render(view)
  end

  defp message_count(view) do
    view
    |> render_after_update()
    |> Floki.parse_document!()
    |> Floki.find("[data-role=event-count]")
    |> Floki.text()
  end

  # Every position shown in the stream, newest first: each row is opened in
  # turn to read its fields.
  defp streamed_positions(view) do
    view |> element("[data-role=event-view]", "Stream") |> render_click()
    view |> element("[data-role=toggle-group]") |> render_click()

    view
    |> render()
    |> Floki.parse_document!()
    |> Floki.find("[data-role=event-row] button")
    |> Floki.attribute("phx-value-row")
    |> Enum.map(fn row ->
      view
      |> element("[data-role=event-row] button[phx-value-row='#{row}']")
      |> render_click()
      |> Floki.parse_document!()
      |> Floki.find("[data-role=event-fields] .bb-event-field")
      |> Enum.find_value(&positions/1)
    end)
  end

  defp positions(field) do
    if Floki.find(field, ".bb-event-field-name") |> Floki.text() == "positions" do
      field |> Floki.find(".bb-event-field-value") |> Floki.text()
    end
  end

  defp assert_flush_fired(view) do
    view_pid = view.pid

    assert_receive {:trace, ^view_pid, :receive,
                    {:phoenix, :send_update, {{EventStream, "event_stream"}, %{event: :flush}}}},
                   1_000
  end

  describe "flush" do
    test "buffers a new message until the flush interval elapses", %{conn: conn, clock: clock} do
      {:ok, view, _html} = mount_host(conn, clock)

      inject(view, [:sensor, :imu], joint_state_message())

      assert message_count(view) == "0 messages"

      flush_now(view)

      assert message_count(view) == "1 message"
    end

    test "batches multiple distinct messages into one render", %{conn: conn, clock: clock} do
      {:ok, view, _html} = mount_host(conn, clock)

      inject(view, [:sensor, :imu], joint_state_message())
      inject(view, [:sensor, :battery], battery_state_message())

      assert message_count(view) == "0 messages"

      flush_now(view)

      assert message_count(view) == "2 messages"
    end

    test "schedules a fresh flush for messages arriving after the previous one fired",
         %{conn: conn, clock: clock} do
      {:ok, view, _html} = mount_host(conn, clock, %{"flush_interval_ms" => 20})
      :erlang.trace(view.pid, true, [:receive])

      inject(view, [:sensor, :imu], joint_state_message())
      assert_flush_fired(view)
      assert message_count(view) == "1 message"

      inject(view, [:sensor, :battery], battery_state_message())
      assert_flush_fired(view)
      assert message_count(view) == "2 messages"
    end
  end

  describe "debounce" do
    test "drops repeats of the same path + payload type within the window",
         %{conn: conn, clock: clock} do
      {:ok, view, _html} = mount_host(conn, clock)

      for _ <- 1..5 do
        inject(view, [:sensor, :imu], joint_state_message())
      end

      flush_now(view)

      assert message_count(view) == "1 message"
    end

    test "lets different payload types from the same path through", %{conn: conn, clock: clock} do
      {:ok, view, _html} = mount_host(conn, clock)

      inject(view, [:sensor, :imu], joint_state_message())
      inject(view, [:sensor, :imu], battery_state_message())
      flush_now(view)

      assert message_count(view) == "2 messages"
    end

    test "lets the same payload type from different paths through", %{conn: conn, clock: clock} do
      {:ok, view, _html} = mount_host(conn, clock)

      inject(view, [:sensor, :imu], joint_state_message())
      inject(view, [:sensor, :arm], joint_state_message())
      flush_now(view)

      assert message_count(view) == "2 messages"
    end

    # The window is an hour long, so every repeat here is held back for certain,
    # and the test closes it by hand rather than waiting for it.
    test "shows the newest repeat once the window closes", %{conn: conn, clock: clock} do
      {:ok, view, _html} = mount_host(conn, clock)

      for position <- [0.1, 0.2, 0.3] do
        inject(view, [:sensor, :imu], joint_state_message(position))
      end

      flush_now(view)
      assert message_count(view) == "1 message"

      close_window(view, [:sensor, :imu], JointState)
      flush_now(view)

      assert message_count(view) == "2 messages"
      assert streamed_positions(view) == ["[0.300]", "[0.100]"]
    end

    test "accepts another message once the debounce window has elapsed",
         %{conn: conn, clock: clock} do
      {:ok, view, _html} =
        mount_host(conn, clock, %{"debounce_window_ms" => @debounce_window_ms})

      inject(view, [:sensor, :imu], joint_state_message())
      flush_now(view)
      assert message_count(view) == "1 message"

      Agent.update(clock, &(&1 + @debounce_window_ms))

      inject(view, [:sensor, :imu], joint_state_message())
      flush_now(view)
      assert message_count(view) == "2 messages"
    end
  end

  describe "interaction with paused" do
    test "freezes the view and counts what arrives until resumed", %{conn: conn, clock: clock} do
      {:ok, view, _html} = mount_host(conn, clock)

      view |> element("[data-role=toggle-pause]") |> render_click()

      inject(view, [:sensor, :imu], joint_state_message())
      inject(view, [:sensor, :battery], battery_state_message())
      flush_now(view)

      assert message_count(view) == "0 messages"
      assert view |> element("[data-role=new-count]") |> render() =~ "2 new"

      view |> element("[data-role=toggle-pause]", "Resume") |> render_click()

      assert message_count(view) == "2 messages"
      refute has_element?(view, "[data-role=new-count]")
    end

    test "a repeat held back while paused is shown on resume", %{conn: conn, clock: clock} do
      {:ok, view, _html} = mount_host(conn, clock)

      inject(view, [:sensor, :imu], joint_state_message(0.1))
      inject(view, [:sensor, :imu], joint_state_message(0.2))
      flush_now(view)
      render_after_update(view)

      view |> element("[data-role=toggle-pause]", "Pause") |> render_click()

      close_window(view, [:sensor, :imu], JointState)
      flush_now(view)

      assert message_count(view) == "1 message"

      view |> element("[data-role=toggle-pause]", "Resume") |> render_click()

      assert message_count(view) == "2 messages"
      assert streamed_positions(view) == ["[0.200]", "[0.100]"]
    end
  end
end
