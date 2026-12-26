# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.CommandTest do
  use BB.LiveView.FeatureCase

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias BB.LiveView.CommandRobot
  alias BB.LiveView.Components.Command
  alias BB.Robot.Runtime

  @panel "[data-panel=operate-commands]"

  describe "command component" do
    test "displays no commands message when robot has no commands", %{conn: conn} do
      conn
      |> visit("/robot")
      |> assert_has("#{@panel} .bb-panel-title", text: "Commands")
      |> assert_has("#{@panel} .bb-empty-state-message", text: "No commands available")
    end
  end

  describe "a robot with categories" do
    setup do
      start_supervised!(CommandRobot)
      :ok
    end

    test "groups commands by category with the category's capacity", %{conn: conn} do
      conn
      |> visit("/command_robot")
      |> assert_has("[data-role=commands-summary]", text: "Nothing running")
      |> assert_has("[data-category=motion] .bb-command-category-name", text: "Motion")
      |> assert_has("[data-category=motion] [data-role=command-capacity]",
        text: "0 of 1 running · one at a time"
      )
      |> assert_has("[data-category=motion] [data-command=run_forever]")
      |> assert_has("[data-category=motion] [data-command=wander]")
      |> assert_has("[data-category=default] [data-command=echo]")
    end

    test "collapses and expands a category", %{conn: conn} do
      conn
      |> visit("/command_robot")
      |> click_button("[data-category=motion] .bb-command-category-toggle", "Motion")
      |> refute_has("[data-command=run_forever]")
      |> click_button("[data-category=motion] .bb-command-category-toggle", "Motion")
      |> assert_has("[data-command=run_forever]")
    end

    test "says what state a command needs when the robot isn't in it", %{conn: conn} do
      conn
      |> visit("/command_robot")
      |> assert_has("[data-command=home] [data-role=command-status]", text: "Requires idle")
      |> assert_has("[data-command=home] button[disabled]", text: "Run")
    end

    test "runs an argument-less command on one click and cancels it", %{conn: conn} do
      conn
      |> visit("/command_robot")
      |> assert_has("[data-command=run_forever] [data-role=command-status]", text: "Ready")
      |> click_button("[data-command=run_forever] button", "Run")
      |> assert_has("[data-command=run_forever][data-status=running]", timeout: 1000)
      |> assert_has("[data-command=run_forever] [phx-hook=Elapsed]")
      |> assert_has("[data-role=commands-summary]", text: "1 running")
      |> assert_has("[data-category=motion] [data-role=command-capacity]",
        text: "1 of 1 running"
      )
      |> assert_has("[data-category=motion] .bb-command-slot[data-filled=true]", count: 1)
      |> click_button("[data-command=run_forever] button", "Cancel")
      |> assert_has("[data-role=last-result][data-outcome=error]",
        text: "run_forever · {:error, :cancelled}",
        timeout: 1000
      )
      |> assert_has("[data-command=run_forever][data-status=ready]")
    end

    test "shows a command blocked while another uses its category", %{conn: conn} do
      session = visit(conn, "/command_robot")

      {:ok, _cmd} = Runtime.execute(CommandRobot, :run_forever, %{})

      session
      |> assert_has("[data-command=wander] [data-role=command-status]",
        text: "Blocked · run_forever is using motion",
        timeout: 1000
      )
      |> assert_has("[data-command=wander] button[disabled]", text: "Run")
    end

    test "cancels a command the dashboard did not start", %{conn: conn} do
      session = visit(conn, "/command_robot")

      # Something other than this dashboard kicks off the command — automation,
      # another operator, an IEx session. The dashboard never sees the pid.
      {:ok, cmd} = Runtime.execute(CommandRobot, :run_forever, %{})
      ref = Process.monitor(cmd)

      session
      |> assert_has("[data-command=run_forever][data-status=running]", timeout: 1000)
      |> click_button("[data-command=run_forever] button", "Cancel")

      assert_receive {:DOWN, ^ref, :process, ^cmd, {:shutdown, :cancelled}}, 1000
    end

    test "runs a command with arguments from its form", %{conn: conn} do
      conn
      |> visit("/command_robot")
      |> assert_has("[data-command=echo] [data-role=command-status]",
        text: "Ready · takes arguments"
      )
      |> refute_has("[data-role=command-form]")
      |> click_button("[data-command=echo] button", "Run")
      |> within("[data-role=command-form]", fn form ->
        form
        |> fill_in("message", with: "hello", exact: false)
        |> click_button("Run")
      end)
      |> assert_has("[data-role=last-result][data-outcome=ok]",
        text: ~s(echo · {:ok, %{message: "hello"}}),
        timeout: 1000
      )
      |> refute_has("[data-role=command-form]")
    end
  end

  describe "only" do
    setup do
      start_supervised!(CommandRobot)
      :ok
    end

    test "shows just the commands it names, still grouped" do
      html =
        render_component(Command, id: "c", robot_module: CommandRobot, only: [:echo, :wander])

      assert html =~ ~s(data-command="echo")
      assert html =~ ~s(data-command="wander")
      refute html =~ ~s(data-command="run_forever")
      refute html =~ ~s(data-command="home")
      assert html =~ "bb-command-category-toggle"
    end

    test "leaves out category rows when only the default category is shown" do
      html = render_component(Command, id: "c", robot_module: CommandRobot, only: [:echo])

      assert html =~ ~s(data-command="echo")
      refute html =~ "bb-command-category-toggle"
    end
  end
end
