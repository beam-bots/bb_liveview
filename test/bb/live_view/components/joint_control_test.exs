# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.JointControlTest do
  use BB.LiveView.FeatureCase

  import Phoenix.ConnTest, only: [get: 2]
  import Phoenix.LiveViewTest

  alias BB.LiveView.Components.JointControl
  alias BB.LiveView.JointRobot.GatedActuator

  describe "joint control component" do
    test "shows empty state when no joints (test robot)", %{conn: conn} do
      conn
      |> visit("/robot")
      |> assert_has("[data-panel=operate-joints] .bb-panel-title", text: "Joints")
      |> assert_has(".bb-empty-state-message", text: "No movable joints found")
    end
  end

  describe "listing joints" do
    setup do
      :persistent_term.put({GatedActuator, BB.LiveView.JointRobot}, self())
      start_supervised!(BB.LiveView.JointRobot)
      :ok
    end

    test "shows every movable joint by name when `only` is :all", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/joint_robot")

      assert joint_names(render(view)) == ~w[elbow finger shoulder thumb wrist]
    end

    test "shows the joints `only` lists, in its order" do
      html =
        render_component(JointControl,
          id: "joints",
          title: "Joints",
          robot_module: BB.LiveView.JointRobot,
          only: [:wrist, :shoulder]
        )

      assert joint_names(html) == ~w[wrist shoulder]
    end

    test "leaves out listed joints that have no single position to set" do
      start_supervised!(BB.LiveView.PlanarRobot)

      html =
        render_component(JointControl,
          id: "joints",
          title: "Joints",
          robot_module: BB.LiveView.PlanarRobot,
          only: [:ground, :shoulder]
        )

      assert joint_names(html) == ~w[shoulder]
    end

    test "marks the joints without an actuator as simulated", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/joint_robot")

      assert has_element?(view, "[data-joint=thumb] .bb-joint-sim", "sim")
      refute has_element?(view, "[data-joint=shoulder] .bb-joint-sim")
    end

    test "disables the sliders with a hint while disarmed", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/joint_robot")

      assert has_element?(view, "[data-role=joints-hint]", "Arm the robot to move joints.")
      assert has_element?(view, "#bb-set-position-shoulder input[type=range][disabled]")
    end

    test "enables the sliders once armed", %{conn: conn} do
      :ok = BB.Safety.arm(BB.LiveView.JointRobot)
      {:ok, view, _html} = live(conn, "/joint_robot")

      refute has_element?(view, "[data-role=joints-hint]")
      refute has_element?(view, "#bb-set-position-shoulder input[type=range][disabled]")
    end
  end

  describe "moving a slider" do
    setup do
      :persistent_term.put({GatedActuator, BB.LiveView.JointRobot}, self())
      start_supervised!(BB.LiveView.JointRobot)
      :ok = BB.Safety.arm(BB.LiveView.JointRobot)
      :ok
    end

    test "shows the refusal when the actuator won't take a position", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/joint_robot")

      html =
        view
        |> element("#bb-set-position-shoulder")
        |> render_change(%{"joint" => "shoulder", "value" => "0.5"})

      assert html =~ "does not accept"
    end

    test "says the command is still queued when the actuator is slow to answer", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/joint_robot")

      html =
        view
        |> element("#bb-set-position-elbow")
        |> render_change(%{"joint" => "elbow", "value" => "0.5"})

      assert html =~ "still queued"

      assert_receive {:holding, actuator, _message}
      send(actuator, :release)
      assert_receive {:applied, _message}
    end

    test "says the command was not delivered when the actuator is not running", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/joint_robot")

      html =
        view
        |> element("#bb-set-position-wrist")
        |> render_change(%{"joint" => "wrist", "value" => "0.5"})

      assert html =~ "was not delivered"
    end

    test "a simulated joint drives the joints that mimic it", %{conn: conn} do
      BB.subscribe(BB.LiveView.JointRobot, [:sensor],
        message_types: [BB.Message.Sensor.JointState]
      )

      {:ok, view, _html} = live(conn, "/joint_robot")

      view
      |> element("#bb-set-position-thumb")
      |> render_change(%{"joint" => "thumb", "value" => "0.5"})

      assert_receive {:bb, _path,
                      %BB.Message{payload: %{names: [:finger], positions: [position]}}}

      assert_in_delta position, -0.5, 1.0e-9
    end
  end

  defp joint_names(html) do
    html
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("[data-role=joint]")
    |> LazyHTML.attribute("data-joint")
  end
end
