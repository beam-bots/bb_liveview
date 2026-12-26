# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.PanelTest do
  # The robot's registry is global.
  use BB.LiveView.ConnCase, async: false

  import Phoenix.LiveViewTest,
    only: [element: 2, has_element?: 2, live: 2, render: 1, render_click: 1]

  alias BB.LiveView.Panel
  alias BB.LiveView.ReadingsRobot
  alias BB.Math.{Quaternion, Vec3}
  alias BB.Message.Sensor.{BatteryState, Imu, PowerState, Range}

  @battery "readings-custom"
  @bus "readings-custom-2"
  @imu "readings-custom-3"
  @sonar "readings-custom-4"

  setup do
    start_supervised!(ReadingsRobot)
    :ok
  end

  describe "sensor_topic/2" do
    test "is where the sensor publishes, however it is attached" do
      for sensor <- [:battery, :bus, :imu, :sonar] do
        path = GenServer.call(BB.Process.whereis(ReadingsRobot, sensor), :path)
        assert Panel.sensor_topic(ReadingsRobot, sensor) == [:sensor | path]
      end
    end
  end

  describe "a panel watching a sensor" do
    test "waits for the first message", %{conn: conn} do
      view = live_readings(conn)

      assert has_element?(view, panel(@bus, "[data-role=panel-waiting]"))
      refute has_element?(view, panel(@bus, "[data-role=panel-cell]"))
    end

    test "shows the newest message when the dashboard hands it over", %{conn: conn} do
      view = live_readings(conn)

      publish(:bus, PowerState, voltage: 11.0, current: 0.5)
      publish(:bus, PowerState, voltage: 12.25, current: -1.5, power: 18.4)
      flush(view, @bus)

      html = view |> element(panel(@bus)) |> render()
      assert html =~ "12.25"
      assert html =~ "-1.50"
      assert html =~ "18.4"
      refute html =~ "11.00"
    end

    test "only hears its own sensor", %{conn: conn} do
      view = live_readings(conn)

      publish(:imu, Imu, imu_attrs())
      flush(view, @bus)

      assert has_element?(view, panel(@bus, "[data-role=panel-waiting]"))
    end

    test "stops being handed messages when its screen goes", %{conn: conn} do
      view = live_readings(conn)

      view |> element("[data-role=screen-tab][data-screen=events]") |> render_click()
      publish(:bus, PowerState, voltage: 11.0, current: 0.5)
      flush(view, @bus)

      refute has_element?(view, panel(@bus))
      refute Map.has_key?(watches(view), @bus)
    end

    # A panel announces its watch with a message to the dashboard, so an
    # update that ran just before its screen went can announce it just
    # after, when there is no panel left to hand messages to.
    test "isn't watched again by an announcement that arrives after its screen went", %{
      conn: conn
    } do
      view = live_readings(conn)
      %{target: target, topics: topics, interval: interval} = Map.fetch!(watches(view), @bus)

      view |> element("[data-role=screen-tab][data-screen=events]") |> render_click()
      send(view.pid, {Panel, :watch, @bus, target, {topics, interval}})
      render(view)

      refute Map.has_key?(watches(view), @bus)
    end
  end

  describe "a panel coming back on screen" do
    test "watches again", %{conn: conn} do
      view = live_readings(conn)

      view |> element("[data-role=screen-tab][data-screen=events]") |> render_click()
      view |> element("[data-role=screen-tab][data-screen=readings]") |> render_click()
      render(view)

      publish(:bus, PowerState, voltage: 12.25, current: 0.5)
      flush(view, @bus)

      assert view |> element(panel(@bus)) |> render() =~ "12.25"
    end
  end

  describe "the message-type panels" do
    test "PowerState says when power isn't measured", %{conn: conn} do
      view = live_readings(conn)

      publish(:bus, PowerState, voltage: 12.0, current: 0.5)
      flush(view, @bus)

      assert view |> element(panel(@bus)) |> render() =~ "Not measured"
      assert has_element?(view, panel(@bus, "#readings-custom-2-voltage[phx-hook=Sparkline]"))
    end

    test "BatteryState shows charge, status and health", %{conn: conn} do
      view = live_readings(conn)

      publish(:battery, BatteryState,
        voltage: 24.1,
        current: -2.0,
        percentage: 0.72,
        power_supply_status: :discharging,
        power_supply_health: :overheat
      )

      flush(view, @battery)

      html = view |> element(panel(@battery)) |> render()
      assert html =~ "72"
      assert html =~ "Discharging"
      assert has_element?(view, panel(@battery, ".bb-badge-danger"))
    end

    test "BatteryState says when there's no battery", %{conn: conn} do
      view = live_readings(conn)

      publish(:battery, BatteryState, voltage: 0.0, present: false)
      flush(view, @battery)

      assert has_element?(view, panel(@battery, "[data-role=battery-absent]"))
    end

    test "Imu shows the orientation in degrees", %{conn: conn} do
      view = live_readings(conn)

      publish(
        :imu,
        Imu,
        imu_attrs(orientation: Quaternion.from_axis_angle(Vec3.unit_z(), :math.pi() / 2))
      )

      flush(view, @imu)

      assert view |> element(panel(@imu)) |> render() =~ "90.00"
    end

    test "Range shows the distance, that nothing is in range, or that something is too close", %{
      conn: conn
    } do
      view = live_readings(conn)

      publish(:sonar, Range, range_attrs(range: 1.5))
      flush(view, @sonar)
      assert view |> element(panel(@sonar)) |> render() =~ "1.50"

      publish(:sonar, Range, range_attrs(range: :infinity))
      flush(view, @sonar)
      assert has_element?(view, panel(@sonar, "[data-role=out-of-range]"))

      publish(:sonar, Range, range_attrs(range: 0.01))
      flush(view, @sonar)
      assert has_element?(view, panel(@sonar, "[data-role=too-close]"))
    end
  end

  # The panels are rendered once the dashboard has loaded the robot, after
  # mounting, and say what they watch as they render; a render waits for
  # both.
  defp live_readings(conn) do
    {:ok, view, _html} = live(conn, "/readings_robot")
    render(view)
    view
  end

  defp panel(id, selector \\ ""), do: "[data-panel=#{id}] #{selector}"

  defp publish(sensor, payload, attrs) do
    BB.publish(
      ReadingsRobot,
      Panel.sensor_topic(ReadingsRobot, sensor),
      BB.Message.new!(payload, sensor, attrs)
    )
  end

  # Hands over what the dashboard is holding for the panel without waiting
  # for its refresh, by sending the flush it scheduled, then waits for the
  # panel to have it: the dashboard delivers with `send_update/3`, which is
  # one more message to itself.
  defp flush(view, id) do
    case watches(view) do
      %{^id => %{flush: flush}} when is_reference(flush) ->
        send(view.pid, {Panel, :flush, id, flush})

      _nothing_waiting ->
        :ok
    end

    render(view)
    render(view)
  end

  defp watches(view), do: :sys.get_state(view.pid).socket.private.bb_watches

  defp imu_attrs(attrs \\ []) do
    Keyword.merge(
      [
        orientation: Quaternion.identity(),
        angular_velocity: Vec3.zero(),
        linear_acceleration: Vec3.new(0.0, 0.0, 9.81)
      ],
      attrs
    )
  end

  defp range_attrs(attrs) do
    Keyword.merge(
      [radiation_type: :ultrasound, field_of_view: 0.5, min_range: 0.02, max_range: 4.0],
      attrs
    )
  end
end
