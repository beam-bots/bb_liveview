# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.DashboardLiveTest do
  use BB.LiveView.FeatureCase

  import Phoenix.ConnTest, only: [get: 2, html_response: 2]
  import Phoenix.LiveViewTest, only: [has_element?: 2, live: 2, render: 1]

  alias BB.LiveView.DashboardRobot

  describe "status strip" do
    test "shows the robot's name", %{conn: conn} do
      conn
      |> visit("/robot")
      |> assert_has("h1", text: "TestRobot")
    end

    test "shows the connection status", %{conn: conn} do
      conn
      |> visit("/robot")
      |> assert_has(".bb-connection-status")
    end

    test "shows the safety pill and running commands", %{conn: conn} do
      conn
      |> visit("/robot")
      |> assert_has(".bb-status-strip [data-role=safety]")
      |> assert_has(".bb-status-strip [data-role=running-commands]", text: "Idle")
    end

    test "restores the saved theme before the stylesheet loads", %{conn: conn} do
      html = conn |> get("/robot") |> html_response(200)

      assert html =~ ~s[localStorage.getItem("bb-theme")]
      refute html =~ "@theme_script"
    end

    test "has a theme toggle", %{conn: conn} do
      conn
      |> visit("/robot")
      |> assert_has("#bb-theme-toggle[phx-hook=ThemeToggle]")
    end
  end

  describe "default screens" do
    test "a robot without parameters gets Operate, Alarms and Events", %{conn: conn} do
      conn
      |> visit("/robot")
      |> assert_has("[data-role=screen-tab]", count: 3)
      |> assert_has("[data-role=screen-tab][data-screen=operate]", text: "Operate")
      |> assert_has("[data-role=screen-tab][data-screen=alarms]", text: "Alarms")
      |> assert_has("[data-role=screen-tab][data-screen=events]", text: "Events")
      |> refute_has("[data-role=screen-tab][data-screen=tune]")
    end

    test "opens on the first screen", %{conn: conn} do
      conn
      |> visit("/robot")
      |> assert_has("[data-role=screen][data-screen=operate]")
      |> assert_has("[data-role=screen-tab][aria-current=page]", text: "Operate")
    end

    test "Operate has the 3D view in the main region and controls in the side", %{conn: conn} do
      conn
      |> visit("/robot")
      |> assert_has(".bb-region-main [data-panel=operate-visualisation]")
      |> assert_has(".bb-region-main [phx-hook=Visualisation]")
      |> refute_has("[role=tablist][aria-label=View]")
      |> assert_has(".bb-region-side [data-panel=operate-commands]")
      |> assert_has(".bb-region-side [data-panel=operate-joints]")
    end

    test "the Events screen is reachable by its tab", %{conn: conn} do
      conn
      |> visit("/robot")
      |> click_link("[data-role=screen-tab]", "Events")
      |> assert_has("[data-role=screen][data-screen=events]")
      |> assert_has("[data-panel=events-event_stream] .bb-event-stream")
      |> refute_has("[data-panel=operate-visualisation]")
    end

    test "an unknown screen falls back to the first", %{conn: conn} do
      conn
      |> visit("/robot?screen=nope")
      |> assert_has("[data-role=screen][data-screen=operate]")
    end

    test "a robot with parameters also gets Tune", %{conn: conn} do
      start_supervised!(BB.LiveView.ParameterRobot)

      conn
      |> visit("/parameter_robot")
      |> assert_has("[data-role=screen-tab][data-screen=tune]", text: "Tune")
      |> click_link("[data-role=screen-tab]", "Tune")
      |> assert_has("[data-panel=tune-parameters] .bb-parameters")
    end
  end

  describe "declared screens" do
    setup do
      start_supervised!(DashboardRobot)
      :ok
    end

    test "replace the defaults, with Alarms and Events last", %{conn: conn} do
      conn
      |> visit("/dashboard_robot")
      |> assert_has("[data-role=screen-tab]", count: 4)
      |> assert_has("[data-role=screen-tab][data-screen=alarms]", text: "Alarms")
      |> assert_has("[data-role=screen-tab][data-screen=operate]", text: "Operate")
      |> assert_has("[data-role=screen-tab][data-screen=monitor]", text: "Wall")
      |> assert_has("[data-role=screen-tab][data-screen=events]", text: "Events")
      |> refute_has("[data-role=screen-tab][data-screen=tune]")
    end

    test "a split screen with two main panels switches between them", %{conn: conn} do
      conn
      |> visit("/dashboard_robot")
      |> assert_has("[role=tablist] [data-role=view-tab]", count: 2)
      |> assert_has("[data-role=view-tab][aria-selected=true]", text: "3D view")
      |> assert_has("[phx-hook=Visualisation]")
      |> refute_has("[data-panel=operate-event_stream] .bb-event-stream")
      |> click_button("[data-role=view-tab]", "Recent")
      |> assert_has("[data-role=view-tab][aria-selected=true]", text: "Recent")
      |> assert_has("[data-panel=operate-event_stream] .bb-event-stream")
      |> refute_has("[phx-hook=Visualisation]")
    end

    test "side panels render in the side region", %{conn: conn} do
      conn
      |> visit("/dashboard_robot")
      |> assert_has(".bb-region-side [data-panel=operate-commands]")
      |> assert_has(".bb-region-side [data-panel=operate-joints]")
    end

    test "a grid screen lays its panels out in columns", %{conn: conn} do
      conn
      |> visit("/dashboard_robot?screen=monitor")
      |> assert_has("[data-role=screen].bb-screen-grid[style*='--bb-columns: 3']")
      |> assert_has("[data-panel=monitor-custom][style*='span 2']")
      |> assert_has("[data-panel=monitor-custom] [data-role=note]", text: "hello")
      |> assert_has("[data-panel=monitor-parameters] .bb-parameters")
    end

    test "a panel module that isn't available says so, and the rest still render", %{conn: conn} do
      conn
      |> visit("/dashboard_robot?screen=monitor")
      |> assert_has("[data-panel=monitor-custom-2] [role=alert]",
        text: "BB.LiveView.DashboardRobot.Missing isn't available."
      )
      |> assert_has("[data-panel=monitor-custom] [data-role=note]", text: "hello")
    end
  end

  describe "joint states" do
    test "every joint's topic reaches the event stream, however fast they come", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/robot?screen=events")

      for joint <- [:j1, :j2, :j3],
          do: send(view.pid, {:bb, [:sensor, joint], joint_state(joint)})

      render(view)

      Phoenix.LiveView.send_update(view.pid, BB.LiveView.Components.EventStream,
        id: "events-event_stream",
        event: :flush
      )

      for topic <- ["sensor.j1", "sensor.j2", "sensor.j3"] do
        assert has_element?(view, "[data-topic='#{topic}']")
      end
    end

    test "don't render the panels on screen again", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/robot")
      render(view)

      test = self()
      handler = {__MODULE__, test}

      :telemetry.attach(
        handler,
        [:phoenix, :live_component, :update, :start],
        fn _event, _measurements, %{component: component, assigns_sockets: assigns_sockets}, _ ->
          for {assigns, _socket} <- assigns_sockets,
              do: send(test, {:panel_update, component, assigns})
        end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler) end)

      for joint <- [:j1, :j2, :j3],
          do: send(view.pid, {:bb, [:sensor, joint], joint_state(joint)})

      render(view)

      refute_received {:panel_update, BB.LiveView.Components.Command, %{title: _}}
    end
  end

  defp joint_state(joint) do
    BB.Message.new!(BB.Message.Sensor.JointState, joint,
      names: [joint],
      positions: [0.5],
      velocities: [],
      efforts: []
    )
  end

  # Alarms belong to the node, and other tests set them too, so these look
  # for their own alarm rather than counting.
  describe "alarms" do
    setup do
      id = {BB.LiveView.TestRobot.Alarms.Overheat, :"joint_#{System.unique_integer([:positive])}"}
      on_exit(fn -> :alarm_handler.clear_alarm(id) end)
      {:ok, id: id, argument: Atom.to_string(elem(id, 1))}
    end

    test "still shows an alarm whose id doesn't start with an atom", %{conn: conn} do
      id = {"probe", System.unique_integer([:positive])}
      on_exit(fn -> :alarm_handler.clear_alarm(id) end)
      :alarm_handler.set_alarm({id, "odd"})

      conn
      |> visit("/robot?screen=alarms")
      |> assert_has("[data-role=alarm-name]", text: inspect(id), timeout: 1_000)
    end

    test "the status strip counts them and links to the Alarms screen", %{conn: conn, id: id} do
      :alarm_handler.set_alarm({id, "too hot"})

      conn
      |> visit("/robot")
      |> assert_has(".bb-status-strip [data-role=alarm-status][href='?screen=alarms']",
        text: "alarm",
        timeout: 1_000
      )
      |> click_link("[data-role=alarm-status]", "alarm")
      |> assert_has("[data-role=screen][data-screen=alarms]")
    end

    test "lists the robot's own alarms with their argument and description", %{
      conn: conn,
      id: id,
      argument: argument
    } do
      :alarm_handler.set_alarm({id, "too hot"})

      conn
      |> visit("/robot?screen=alarms")
      |> assert_has("[data-role=alarm-group]", text: "This robot", timeout: 1_000)
      |> assert_has("[data-role=alarm] [data-role=alarm-name]", text: "Overheat {#{argument}}")
      |> assert_has("[data-role=alarm] [data-role=alarm-description]", text: "too hot")
    end

    test "shows alarms as they are set and cleared", %{conn: conn, id: id, argument: argument} do
      session = visit(conn, "/robot?screen=alarms")
      :alarm_handler.set_alarm({id, "too hot"})

      session =
        assert_has(session, "[data-role=alarm-name]",
          text: "Overheat {#{argument}}",
          timeout: 1_000
        )

      :alarm_handler.clear_alarm(id)

      refute_has(session, "[data-role=alarm-name]",
        text: "Overheat {#{argument}}",
        timeout: 1_000
      )
    end
  end
end
