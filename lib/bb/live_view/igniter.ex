# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

if Code.ensure_loaded?(Igniter) do
  defmodule BB.LiveView.Igniter do
    @moduledoc false

    # Writing a robot's dashboard, for `bb_liveview.install` and
    # `bb_liveview.upgrade`.

    alias Igniter.Code.{Common, Function}
    alias Igniter.Project.Module, as: ProjectModule

    @extension BB.LiveView.Dashboard

    @type outcome :: :added | :declared | :skipped

    @doc """
    Adds the dashboard extension to `robot` and a `dashboard` section with an
    Operate and a Tune screen.

    `:drive` is the code of a drive panel's options, such as
    `"publish: {MyRobot.Drive, :tick}, stop: {MyRobot.Drive, :stop}"`, put at
    the top of Operate's side region.

    Leaves a robot that already has a `dashboard` section as it is
    (`:declared`). Warns, with the code to add by hand, when the robot isn't
    a module of this project or doesn't `use BB` itself (`:skipped`).
    """
    @spec add_dashboard(Igniter.t(), module(), keyword()) :: {Igniter.t(), outcome()}
    def add_dashboard(igniter, robot, opts \\ []) do
      case ProjectModule.module_exists(igniter, robot) do
        {true, igniter} ->
          igniter
          |> Spark.Igniter.add_extension(robot, BB, :extensions, @extension)
          |> add_section(robot, opts)

        {false, igniter} ->
          {Igniter.add_warning(igniter, manual(robot, opts, "isn't a module in this project")),
           :skipped}
      end
    end

    @doc "The `dashboard` section `add_dashboard/3` writes, as code."
    @spec section(keyword()) :: String.t()
    def section(opts \\ []), do: "dashboard do\n#{indent(screens(opts))}end\n"

    defp screens(opts) do
      drive = if drive = opts[:drive], do: "drive #{drive}\n    ", else: ""

      """
      screen :operate do
        main do
          visualisation()
          camera()
        end

        side do
          #{drive}commands()
          joints()
        end
      end

      screen :tune do
        main do
          parameters()
        end
      end
      """
    end

    defp add_section(igniter, robot, opts) do
      case Spark.Igniter.has_extension(igniter, robot, BB, :extensions, @extension) do
        {igniter, true} ->
          if declares_dashboard?(igniter, robot) do
            {igniter, :declared}
          else
            {write_section(igniter, robot, opts), :added}
          end

        {igniter, false} ->
          {Igniter.add_warning(igniter, manual(robot, opts, "doesn't `use BB` itself")), :skipped}
      end
    end

    defp declares_dashboard?(igniter, robot) do
      {:ok, {_igniter, _source, zipper}} = ProjectModule.find_module(igniter, robot)

      with {:ok, body} <- Common.move_to_do_block(zipper),
           {:ok, _dashboard} <-
             Function.move_to_function_call_in_current_scope(body, :dashboard, 1) do
        true
      else
        _ -> false
      end
    end

    defp write_section(igniter, robot, opts) do
      Spark.Igniter.update_dsl(igniter, robot, [{:section, :dashboard}], nil, fn zipper ->
        {:ok, Common.add_code(zipper, screens(opts))}
      end)
    end

    defp manual(robot, opts, reason) do
      """
      bb_liveview could not add a dashboard to #{inspect(robot)}, which #{reason}.
      To add it by hand, put `#{inspect(@extension)}` in the robot's
      `use BB, extensions: [...]` and add:

      #{indent(indent(section(opts)))}
      """
    end

    defp indent(code) do
      code
      |> String.split("\n")
      |> Enum.map_join("\n", &if(&1 == "", do: "", else: "  " <> &1))
    end
  end
end
