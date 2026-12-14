# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.DashboardTest do
  use ExUnit.Case, async: true

  alias BB.LiveView.Dashboard
  alias BB.LiveView.Dashboard.{Panel, Screen}
  alias BB.LiveView.DashboardRobot
  alias Spark.Error.DslError

  describe "screens/2 on a robot with a dashboard section" do
    test "returns the declared screens, then Events" do
      assert [:operate, :monitor, :events] =
               DashboardRobot |> Dashboard.screens() |> Enum.map(& &1.name)
    end

    test "puts Alarms between the declared screens and Events when there are alarms" do
      assert [:operate, :monitor, :alarms, :events] =
               DashboardRobot |> Dashboard.screens(alarms?: true) |> Enum.map(& &1.name)
    end

    test "keeps the panels of each region in order" do
      [operate | _] = Dashboard.screens(DashboardRobot)

      assert [%Panel{type: :visualisation}, %Panel{type: :event_stream, filter: [:command]}] =
               operate.main.panels

      assert [
               %Panel{type: :commands, commands: [:run_forever]},
               %Panel{type: :joints, joints: [:waist]}
             ] =
               operate.side.panels
    end

    test "reads grid options and custom panels" do
      [_, monitor | _] = Dashboard.screens(DashboardRobot)

      assert %Screen{layout: :grid, columns: 3, title: "Wall"} = monitor
      assert Screen.title(monitor) == "Wall"

      assert [
               %Panel{
                 type: :custom,
                 component: DashboardRobot.Note,
                 span: {2, 1},
                 options: [text: "hello"]
               },
               %Panel{type: :custom, component: DashboardRobot.Missing},
               %Panel{type: :parameters, groups: [[:motion, :limits]]}
             ] = monitor.panels
    end
  end

  describe "screens/2 on a robot without a dashboard section" do
    test "gives Operate and Events" do
      assert [%Screen{name: :operate} = operate, %Screen{name: :events}] =
               Dashboard.screens(BB.LiveView.CommandRobot)

      assert [:visualisation] = Enum.map(operate.main.panels, & &1.type)
      assert [:commands, :joints] = Enum.map(operate.side.panels, & &1.type)
    end

    test "adds cameras and Tune when the robot has them" do
      assert [operate, %Screen{name: :tune}, %Screen{name: :events}] =
               Dashboard.screens(BB.LiveView.CommandRobot, cameras?: true, parameters?: true)

      assert [:visualisation, :camera] = Enum.map(operate.main.panels, & &1.type)
      assert [:commands, :joints] = Enum.map(operate.side.panels, & &1.type)
    end

    test "puts Alarms before Events when there are alarms" do
      assert [%Screen{name: :operate}, %Screen{name: :alarms}, %Screen{name: :events}] =
               Dashboard.screens(BB.LiveView.CommandRobot, alarms?: true)
    end

    test "works for a module that isn't a robot at all" do
      assert [%Screen{name: :operate}, %Screen{name: :events}] =
               Dashboard.screens(BB.LiveView.TestRobot)
    end
  end

  describe "compiling a dashboard" do
    test "refuses a joint the robot doesn't have" do
      assert_dsl_error(
        "screen :s do\n side do\n joints [:elbow]\n end\n end",
        "no movable joint named `:elbow`"
      )
    end

    test "refuses a fixed joint" do
      assert_dsl_error(
        "screen :s do\n side do\n joints [:bolt]\n end\n end",
        "no movable joint named `:bolt`"
      )
    end

    test "refuses a joint that has no single position to set" do
      assert_dsl_error(
        "screen :s do\n side do\n joints [:slide]\n end\n end",
        "no movable joint named `:slide`"
      )
    end

    test "refuses a command the robot doesn't have" do
      assert_dsl_error(
        "screen :s do\n side do\n commands [:fly]\n end\n end",
        "no command named `:fly`"
      )
    end

    test "refuses a camera that isn't a sensor" do
      assert_dsl_error(
        "screen :s do\n main do\n camera :nope\n end\n end",
        "no sensor named `:nope`"
      )
    end

    test "refuses a parameter group the robot doesn't have" do
      assert_dsl_error(
        "screen :s do\n main do\n parameters [[:motion, :nope]]\n end\n end",
        "no parameter group or bridge at `[:motion, :nope]`"
      )
    end

    test "accepts names the robot has" do
      assert {_module, _binary} =
               compile_robot("""
               screen :s do
                 main do
                   camera :eye
                   parameters [:motion, [:motion, :limits]]
                 end

                 side do
                   joints [:waist]
                   commands [:go]
                 end
               end
               """)
    end

    test "refuses panels placed directly on a split screen" do
      assert_dsl_error("screen :s do\n joints()\n end", "use `layout: :grid`")
    end

    test "refuses regions on a grid screen" do
      assert_dsl_error(
        "screen :s do\n layout :grid\n main do\n joints()\n end\n end",
        "holds panels directly"
      )
    end

    test "refuses span on a split screen" do
      assert_dsl_error(
        "screen :s do\n main do\n joints span: {2, 1}\n end\n end",
        "`span` only applies"
      )
    end

    test "refuses columns on a split screen" do
      assert_dsl_error(
        "screen :s do\n columns 3\n main do\n joints()\n end\n end",
        "`columns` only applies to a `:grid` screen"
      )
    end

    test "refuses a span wider than the grid" do
      assert_dsl_error(
        "screen :s do\n layout :grid\n columns 2\n joints span: {3, 1}\n end",
        "`span` is 3 columns wide, but the screen has 2"
      )
    end

    test "refuses a span wider than the grid's default four columns" do
      assert_dsl_error(
        "screen :s do\n layout :grid\n joints span: {5, 1}\n end",
        "but the screen has 4"
      )
    end

    test "refuses an empty region" do
      assert_dsl_error(
        "screen :s do\n main do\n joints()\n end\n side do\n end\n end",
        "`side` needs at least one panel"
      )
    end

    test "refuses a drive panel without its functions" do
      assert_dsl_error(
        "screen :s do\n side do\n drive publish: {M, :tick}\n end\n end",
        "required :stop option not found"
      )
    end

    test "builds a drive panel from its options, with defaults for the rest" do
      {module, _binary} =
        compile_robot(
          "screen :s do\n side do\n drive publish: {M, :tick}, stop: {M, :stop}, turn_scale: 0.5\n end\n end"
        )

      assert [%Screen{side: %{panels: [panel]}}] = Dashboard.declared_screens(module)

      assert %Panel{
               type: :drive,
               publish: {M, :tick},
               stop: {M, :stop},
               rate: 20,
               throttle_scale: 1.0,
               turn_scale: 0.5
             } = panel
    end

    test "refuses two screens with the same name" do
      assert_dsl_error(
        "screen :s do\n main do\n joints()\n end\n end\n screen :s do\n main do\n commands()\n end\n end",
        "there is already a screen named `:s`"
      )
    end

    test "refuses a screen named events" do
      assert_dsl_error("screen :events do\n main do\n joints()\n end\n end", "reserved")
    end

    test "refuses a screen named alarms" do
      assert_dsl_error("screen :alarms do\n main do\n joints()\n end\n end", "reserved")
    end

    test "refuses a panel module's options that don't suit its schema" do
      assert_dsl_error(
        "screen :s do\n main do\n panel {BB.LiveView.Panel.PowerState, sensor: :eye, colour: :red}\n end\n end",
        "unknown options [:colour]"
      )
    end

    test "refuses a panel module's sensor the robot doesn't have" do
      assert_dsl_error(
        "screen :s do\n main do\n panel {BB.LiveView.Panel.PowerState, sensor: :nope}\n end\n end",
        "no sensor named `:nope`"
      )
    end

    test "refuses a panel module option the dashboard gives every panel" do
      assert_dsl_error(
        "screen :s do\n main do\n panel {Nowhere.Panel, robot_module: Other}\n end\n end",
        "the dashboard gives every panel `robot_module`"
      )
    end

    test "refuses a title among a panel module's options, saying where it goes" do
      assert_dsl_error(
        "screen :s do\n main do\n panel {BB.LiveView.Panel.PowerState, sensor: :eye, title: \"Power\"}\n end\n end",
        "write `panel {Module, options}, title:"
      )
    end

    test "leaves a panel module it can't load to be checked when it's rendered" do
      assert {_module, _binary} =
               compile_robot(
                 "screen :s do\n main do\n panel {Nowhere.Panel, colour: :red}\n end\n end"
               )
    end

    test "still refuses a sensor the robot doesn't have for a panel module it can't load" do
      assert_dsl_error(
        "screen :s do\n main do\n panel {Nowhere.Panel, sensor: :nope}\n end\n end",
        "no sensor named `:nope`"
      )
    end

    test "refuses a refresh rate of zero" do
      assert_dsl_error(
        "screen :s do\n main do\n panel {BB.LiveView.Panel.PowerState, sensor: :eye, refresh_rate: ~u(0 hertz)}\n end\n end",
        "a refresh rate must be above zero"
      )
    end

    test "accepts a panel module's options, with a refresh rate in units" do
      assert {_module, _binary} =
               compile_robot("""
               screen :s do
                 main do
                   panel {BB.LiveView.Panel.PowerState, sensor: :eye, refresh_rate: ~u(2 hertz)}
                 end
               end
               """)
    end
  end

  defp assert_dsl_error(dashboard, message) do
    error = assert_raise DslError, fn -> compile_robot(dashboard) end
    assert Exception.message(error) =~ message
  end

  defp compile_robot(dashboard) do
    module = Module.concat(__MODULE__, "Robot#{System.unique_integer([:positive])}")

    Code.compile_string("""
    defmodule #{inspect(module)} do
      use BB, extensions: [BB.LiveView.Dashboard]

      commands do
        command :go do
          handler BB.LiveView.CommandRobot.RunForever
        end
      end

      parameters do
        group :motion do
          group :limits do
            param :speed, type: :float, default: 1.0
          end
        end
      end

      topology do
        link :base_link do
          sensor :eye, {BB.Sensor.Mimic, source: :waist}

          joint :waist do
            type :revolute

            limit do
              effort ~u(1 newton_meter)
              velocity ~u(1 degree_per_second)
            end

            link :arm_link do
              joint :bolt do
                type :fixed

                link :tool_link do
                end
              end

              joint :slide do
                type :planar

                axis do
                end

                link :carriage_link do
                end
              end
            end
          end
        end
      end

      dashboard do
        #{dashboard}
      end
    end
    """)
    |> List.last()
  end
end
