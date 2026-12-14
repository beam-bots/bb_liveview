# SPDX-FileCopyrightText: 2026 Lars Wikman
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.DriveTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias BB.LiveView.Dashboard.Panel
  alias BB.LiveView.Drive
  alias BB.LiveView.DriveRobot

  @endpoint BB.LiveView.TestEndpoint

  setup do
    Process.register(self(), :drive_test_listener)
    start_supervised!(DriveRobot)
    {:ok, conn: build_conn()}
  end

  defp drive_view(conn) do
    {:ok, view, _html} = live(conn, "/drive_robot")
    # Let the dashboard finish loading.
    render(view)
    view
  end

  defp take_control(view) do
    view |> element("#operate-drive button", "Take control") |> render_click()
    view
  end

  defp hook(view, event, params),
    do: view |> element("#operate-drive") |> render_hook(event, params)

  test "only appears when the dashboard has a drive", %{conn: conn} do
    view = drive_view(conn)
    assert has_element?(view, "#operate-drive")

    {:ok, plain, _html} = live(conn, "/robot")
    render(plain)
    refute has_element?(plain, "#operate-drive")
  end

  test "ignores ticks until control is taken", %{conn: conn} do
    view = drive_view(conn)
    assert has_element?(view, "#operate-drive[data-in-control=false]")

    # `publish` is called inside the event handler, and `render_hook/3` waits
    # for it, so a tick would already be here.
    hook(view, "drive", %{"throttle" => 1, "turn" => 0})
    refute_received {:tick, _, _, _}
  end

  test "Take control is disabled while the robot is disarmed", %{conn: conn} do
    view = drive_view(conn)
    assert has_element?(view, "#operate-drive button[disabled]", "Take control")
    assert has_element?(view, "[data-role=drive-note]", "Arm the robot to drive.")
  end

  test "a page can't take control of a disarmed robot", %{conn: conn} do
    view = drive_view(conn)

    hook(view, "toggle_control", %{})
    assert has_element?(view, "#operate-drive[data-in-control=false]")

    hook(view, "drive", %{"throttle" => 1, "turn" => -1})
    refute_received {:tick, _, _, _}
  end

  describe "while armed" do
    setup do
      :ok = BB.Safety.arm(DriveRobot)
    end

    test "says how to drive before control is taken", %{conn: conn} do
      view = drive_view(conn)

      assert has_element?(
               view,
               "[data-role=drive-note]",
               "Take control, then hold W A S D or the arrow keys."
             )
    end

    test "ticks call publish with the scaled, clamped command", %{conn: conn} do
      view = conn |> drive_view() |> take_control()
      assert has_element?(view, "#operate-drive[data-in-control=true]")

      hook(view, "drive", %{"throttle" => 1, "turn" => -1})
      assert_receive {:tick, DriveRobot, 0.5, -1.0}

      # Out-of-range values are clamped before scaling.
      hook(view, "drive", %{"throttle" => -7, "turn" => 3})
      assert_receive {:tick, DriveRobot, -0.5, 1.0}

      assert has_element?(view, "[data-role=drive-bar][data-name=Throttle]", "−0.50")
      assert has_element?(view, "[data-role=drive-bar][data-name=Turn]", "+1.00")
    end

    test "disarming while in control calls stop and releases control", %{conn: conn} do
      view = conn |> drive_view() |> take_control()
      hook(view, "drive", %{"throttle" => 1, "turn" => 0})
      assert_receive {:tick, DriveRobot, 0.5, +0.0}

      :ok = BB.Safety.disarm(DriveRobot)
      assert_receive {:stop, DriveRobot}

      assert has_element?(view, "#operate-drive[data-in-control=false]")
      assert has_element?(view, "#operate-drive button[disabled]", "Take control")
      assert has_element?(view, "[data-role=drive-note]", "Arm the robot to drive.")

      hook(view, "drive", %{"throttle" => 1, "turn" => 0})
      refute_received {:tick, _, _, _}
    end

    test "arming again doesn't give control back", %{conn: conn} do
      view = conn |> drive_view() |> take_control()

      :ok = BB.Safety.disarm(DriveRobot)
      assert_receive {:stop, DriveRobot}
      :ok = BB.Safety.arm(DriveRobot)

      assert has_element?(view, "#operate-drive[data-in-control=false]")
      hook(view, "drive", %{"throttle" => 1, "turn" => 0})
      refute_received {:tick, _, _, _}
    end

    test "drive_stop and releasing control both call stop", %{conn: conn} do
      view = conn |> drive_view() |> take_control()

      hook(view, "drive_stop", %{})
      assert_receive {:stop, DriveRobot}

      view |> element("#operate-drive button", "Release") |> render_click()
      assert_receive {:stop, DriveRobot}
      assert has_element?(view, "#operate-drive[data-in-control=false]")
    end

    test "malformed ticks are ignored", %{conn: conn} do
      view = conn |> drive_view() |> take_control()

      hook(view, "drive", %{"throttle" => "fast", "turn" => 0})
      refute_received {:tick, _, _, _}
    end

    test "Esc releases control and stops the robot", %{conn: conn} do
      view = conn |> drive_view() |> take_control()

      hook(view, "release_control", %{})
      assert_receive {:stop, DriveRobot}
      assert has_element?(view, "#operate-drive[data-in-control=false]")
    end

    test "a second Esc doesn't take control back", %{conn: conn} do
      view = conn |> drive_view() |> take_control()

      hook(view, "release_control", %{})
      assert_receive {:stop, DriveRobot}

      hook(view, "release_control", %{})
      refute_received {:stop, DriveRobot}
      assert has_element?(view, "#operate-drive[data-in-control=false]")
    end

    test "says how to let go once in control", %{conn: conn} do
      view = conn |> drive_view() |> take_control()

      assert has_element?(
               view,
               "[data-role=drive-note]",
               "You have control. Press Esc or Release to let go."
             )
    end
  end

  describe "BB.LiveView.Drive" do
    test "available?/1 checks the functions exist" do
      assert Drive.available?(
               drive_panel(
                 publish: {BB.LiveView.DriveRecorder, :tick},
                 stop: {BB.LiveView.DriveRecorder, :stop}
               )
             )

      refute Drive.available?(
               drive_panel(publish: {BB.LiveView.DriveRecorder, :nope}, stop: {Nope, :stop})
             )
    end
  end

  defp drive_panel(fields), do: struct!(%Panel{type: :drive}, fields)
end
