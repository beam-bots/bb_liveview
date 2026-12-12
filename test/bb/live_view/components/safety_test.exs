# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.SafetyTest do
  use BB.LiveView.FeatureCase

  alias BB.LiveView.DashboardRobot

  describe "without a running robot" do
    test "shows disarmed with only the Arm action", %{conn: conn} do
      conn
      |> visit("/robot")
      |> assert_has("[data-role=safety][data-state=disarmed]")
      |> assert_has("[data-role=safety-status]", text: "Disarmed")
      |> assert_has("[data-role=safety] button", text: "Arm")
      |> refute_has("[data-role=safety] button", text: "Disarm")
      |> refute_has("[data-role=safety] button", text: "Force disarm")
    end

    test "arming reports that no robot is connected, until dismissed", %{conn: conn} do
      conn
      |> visit("/robot")
      |> click_button("[data-role=safety] button", "Arm")
      |> assert_has(".bb-safety-message[role=alert]", text: "No valid robot connected")
      |> click_button(".bb-safety-message button", "Dismiss")
      |> refute_has(".bb-safety-message")
    end
  end

  describe "with a running robot" do
    setup do
      start_supervised!(DashboardRobot)
      :ok
    end

    test "Arm arms the robot and offers Disarm", %{conn: conn} do
      conn
      |> visit("/dashboard_robot")
      |> click_button("[data-role=safety] button", "Arm")
      |> assert_has("[data-role=safety][data-state=armed]", timeout: 1000)
      |> assert_has("[data-role=safety] button", text: "Disarm")
      |> refute_has("[data-role=safety] button", text: "Arm")

      assert BB.Safety.state(DashboardRobot) == :armed
    end

    test "Disarm disarms the robot", %{conn: conn} do
      :ok = BB.Safety.arm(DashboardRobot)

      conn
      |> visit("/dashboard_robot")
      |> assert_has("[data-role=safety][data-state=armed]")
      |> click_button("[data-role=safety] button", "Disarm")
      |> assert_has("[data-role=safety][data-state=disarmed]", timeout: 1000)

      assert BB.Safety.state(DashboardRobot) == :disarmed
    end

    test "follows arming from elsewhere", %{conn: conn} do
      session =
        conn
        |> visit("/dashboard_robot")
        |> assert_has("[data-role=safety][data-state=disarmed]")

      :ok = BB.Safety.arm(DashboardRobot)

      assert_has(session, "[data-role=safety-status]", text: "Armed", timeout: 1000)
    end

    @tag :capture_log
    test "an error offers force disarm, after a confirmation", %{conn: conn} do
      session =
        conn
        |> visit("/dashboard_robot")
        |> assert_has("[data-role=safety][data-state=disarmed]")

      exhaust_topology(DashboardRobot)

      session
      |> assert_has("[data-role=safety][data-state=error]", timeout: 1000)
      |> assert_has("[data-role=safety-status]", text: "Error")
      |> refute_has("[data-role=safety] button", text: "Arm")
      |> click_button("[data-role=safety] button", "Force disarm…")
      |> assert_has("[data-role=safety-status]", text: "Force disarm?")
      |> click_button("[data-role=safety] button", "Confirm")
      |> assert_has("[data-role=safety][data-state=disarmed]", timeout: 1000)

      assert BB.Safety.state(DashboardRobot) == :disarmed
    end
  end

  # With `topology_max_restarts 0`, killing any child of the topology
  # supervisor makes it give up, which latches the robot in `:error`.
  defp exhaust_topology(robot) do
    topology = BB.Process.whereis(robot, BB.TopologySupervisor)
    topology_ref = Process.monitor(topology)

    topology
    |> Supervisor.which_children()
    |> Enum.find_value(fn {_id, pid, _type, _modules} -> is_pid(pid) && pid end)
    |> Process.exit(:kill)

    assert_receive {:DOWN, ^topology_ref, :process, ^topology, :shutdown}
  end
end
