# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule Mix.Tasks.BbLiveview.UpgradeTest do
  use ExUnit.Case
  import Igniter.Test

  @moduletag :igniter

  @robot_file "lib/test/robot.ex"
  @router_file "lib/test_web/router.ex"

  defp router(mounts) do
    """
    defmodule TestWeb.Router do
      use Phoenix.Router
      import BB.LiveView.Router

      alias Test.Drive

      pipeline :browser do
        plug(:accepts, ["html"])
      end

      scope "/" do
        pipe_through(:browser)
    #{mounts}
      end
    end
    """
  end

  @drive_mount ~s|    bb_dashboard "/", robot: Test.Robot, drive: [publish: {Drive, :tick}, stop: {Drive, :stop}, rate: 10]|

  defp project(mounts, files \\ %{}) do
    test_project(files: Map.merge(%{@router_file => router(mounts)}, files))
    |> Igniter.compose_task("bb.install")
    |> apply_igniter!()
  end

  defp upgrade(igniter, from \\ "0.6.2", to \\ "0.7.0"),
    do: Igniter.compose_task(igniter, "bb_liveview.upgrade", [from, to])

  describe "0.7.0: drive moves from the router into the robot" do
    test "gives the robot a dashboard with the drive panel" do
      project(@drive_mount)
      |> upgrade()
      |> assert_has_patch(@robot_file, """
      + |  use BB, extensions: [BB.LiveView.Dashboard]
      """)
      |> assert_has_patch(@robot_file, """
      + |        drive(
      + |          publish: {Test.Drive, :tick},
      + |          stop: {Test.Drive, :stop},
      + |          rate: 10
      + |        )
      """)
    end

    test "takes drive out of the router" do
      project(@drive_mount)
      |> upgrade()
      |> assert_has_patch(@router_file, """
      - |      robot: Test.Robot,
      - |      drive: [publish: {Drive, :tick}, stop: {Drive, :stop}, rate: 10]
      + |      robot: Test.Robot
      """)
    end

    test "says which robot it moved the drive into" do
      project(@drive_mount)
      |> upgrade()
      |> assert_has_notice(
        &(&1 =~ "Moved `drive:`" and &1 =~ "Test.Robot's `dashboard` section" and
            &1 =~ "compiling before the move")
      )
    end

    test "imports bb_liveview's formatter rules when it moves a drive" do
      project(@drive_mount)
      |> upgrade()
      |> assert_has_patch(".formatter.exs", """
      - |  import_deps: [:bb]
      + |  import_deps: [:bb_liveview, :bb]
      """)
    end

    test "leaves the formatter alone when it moves nothing" do
      project(~s|    bb_dashboard "/", robot: Test.Robot, drive: @drive|)
      |> upgrade()
      |> assert_unchanged(".formatter.exs")
    end

    test "changes nothing when run a second time" do
      project(@drive_mount)
      |> upgrade()
      |> apply_igniter!()
      |> upgrade()
      |> assert_unchanged()
    end

    test "leaves a dashboard without drive alone" do
      project(~s|    bb_dashboard "/", robot: Test.Robot|)
      |> upgrade()
      |> assert_unchanged()
    end

    test "doesn't run when upgrading from 0.7.0 or later" do
      project(@drive_mount)
      |> upgrade("0.7.0", "0.7.1")
      |> assert_unchanged()
    end

    test "moves one drive for a robot mounted twice with the same drive" do
      second = String.replace(@drive_mount, ~s|"/"|, ~s|"/again"|)

      project(@drive_mount <> "\n" <> second)
      |> upgrade()
      |> assert_has_patch(@router_file, """
      14 14   |    bb_dashboard("/",
      15    - |      robot: Test.Robot,
      16    - |      drive: [publish: {Drive, :tick}, stop: {Drive, :stop}, rate: 10]
         15 + |      robot: Test.Robot
      17 16   |    )
      18 17   |
      19 18   |    bb_dashboard("/again",
      20    - |      robot: Test.Robot,
      21    - |      drive: [publish: {Drive, :tick}, stop: {Drive, :stop}, rate: 10]
         19 + |      robot: Test.Robot
      """)
    end

    test "warns, and leaves everything, for a robot mounted with different drives" do
      second =
        @drive_mount
        |> String.replace(~s|"/"|, ~s|"/again"|)
        |> String.replace("rate: 10", "rate: 5")

      project(@drive_mount <> "\n" <> second)
      |> upgrade()
      |> assert_unchanged()
      |> assert_has_warning(&(&1 =~ "mounted more than once with different drives"))
    end

    test "warns, and leaves the router, when drive isn't written out" do
      project(~s|    bb_dashboard "/", robot: Test.Robot, drive: @drive|)
      |> upgrade()
      |> assert_unchanged()
      |> assert_has_warning(&(&1 =~ "its `drive:` isn't written out"))
    end

    test "warns, and leaves the router, when the robot already has a dashboard" do
      robot = """
      defmodule Test.Robot do
        use BB, extensions: [BB.LiveView.Dashboard]

        dashboard do
          screen :mine do
            main do
              joints()
            end
          end
        end
      end
      """

      test_project(files: %{@router_file => router(@drive_mount), @robot_file => robot})
      |> upgrade()
      |> assert_unchanged()
      |> assert_has_warning(
        &(&1 =~ "already\nhas a `dashboard` section" and
            &1 =~ "drive publish: {Test.Drive, :tick}, stop: {Test.Drive, :stop}, rate: 10")
      )
    end

    test "expands aliases written with braces" do
      mount =
        ~s|    bb_dashboard "/", robot: Robot, drive: [publish: {Drive, :tick}, stop: {Drive, :stop}]|

      test_project(
        files: %{
          @router_file =>
            mount
            |> router()
            |> String.replace("alias Test.Drive", "alias Test.{Drive, Robot}")
        }
      )
      |> Igniter.compose_task("bb.install")
      |> apply_igniter!()
      |> upgrade()
      |> assert_has_patch(@robot_file, """
      + |        drive(
      + |          publish: {Test.Drive, :tick},
      + |          stop: {Test.Drive, :stop}
      + |        )
      """)
    end

    test "keeps negative numbers" do
      project(String.replace(@drive_mount, "rate: 10", "turn_scale: -1.0"))
      |> upgrade()
      |> assert_has_patch(@robot_file, """
      + |          turn_scale: -1.0
      """)
    end

    test "moves a drive with a comment inside it" do
      mount = """
          bb_dashboard "/",
            robot: Test.Robot,
            drive: [
              # the wheels
              publish: {Drive, :tick},
              stop: {Drive, :stop}
            ]
      """

      project(mount)
      |> upgrade()
      |> assert_has_patch(@robot_file, """
      + |        drive(
      + |          publish: {Test.Drive, :tick},
      + |          stop: {Test.Drive, :stop}
      + |        )
      """)
    end

    test "warns, and leaves the router, when the robot isn't written out" do
      project(
        ~s|    bb_dashboard "/", robot: @robot, drive: [publish: {Drive, :tick}, stop: {Drive, :stop}]|
      )
      |> upgrade()
      |> assert_unchanged()
      |> assert_has_warning(&(&1 =~ "whose `robot:`\nisn't a module name"))
    end

    test "warns, and leaves the router, when the robot doesn't use BB" do
      robot = """
      defmodule Test.Robot do
        use Test.RobotBase
      end
      """

      test_project(files: %{@router_file => router(@drive_mount), @robot_file => robot})
      |> upgrade()
      |> assert_unchanged()
      |> assert_has_warning(&(&1 =~ "doesn't `use BB` itself"))
    end

    test "warns, and leaves the router, when the robot isn't in the project" do
      test_project(files: %{@router_file => router(@drive_mount)})
      |> upgrade()
      |> assert_unchanged()
      |> assert_has_warning(
        &(&1 =~ "isn't a module in this project" and
            &1 =~ "drive publish: {Test.Drive, :tick}, stop: {Test.Drive, :stop}, rate: 10")
      )
    end
  end
end
