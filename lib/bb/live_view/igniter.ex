# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

if Code.ensure_loaded?(Igniter) do
  defmodule BB.LiveView.Igniter do
    @moduledoc false

    # Writing a robot's dashboard, for `bb_liveview.install` and
    # `bb_liveview.upgrade`.

    alias Igniter.Code.{Common, Function}
    alias Igniter.Code.Keyword, as: CodeKeyword
    alias Igniter.Code.List, as: CodeList
    alias Igniter.Project.Module, as: ProjectModule

    @extension BB.LiveView.Dashboard

    @type outcome :: :added | :declared | :skipped

    @doc """
    Adds the dashboard extension to `robot` and a `dashboard` section with an
    Operate and a Tune screen.

    `:drive` is the code of a drive panel's options, such as
    `"publish: {MyRobot.Drive, :tick}, stop: {MyRobot.Drive, :stop}"`, put at
    the top of Operate's side region.

    Leaves a robot that already has a `dashboard` section, in its own body or
    a fragment, as it is (`:declared`). Warns, with the code to add by hand,
    when the robot isn't a module of this project, doesn't `use BB` itself,
    or names its extensions some other way than a list (`:skipped`).
    """
    @spec add_dashboard(Igniter.t(), module(), keyword()) :: {Igniter.t(), outcome()}
    def add_dashboard(igniter, robot, opts \\ []) do
      with {true, igniter} <- ProjectModule.module_exists(igniter, robot),
           :ok <- extensions_editable(igniter, robot) do
        igniter
        |> Spark.Igniter.add_extension(robot, BB, :extensions, @extension)
        |> add_section(robot, opts)
      else
        {false, igniter} -> skip(igniter, robot, opts, "isn't a module in this project")
        {:error, reason} -> skip(igniter, robot, opts, reason)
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

    # `Spark.Igniter.add_extension/6` can only add to a literal list, and
    # raises on anything else, such as `extensions: @extensions`.
    defp extensions_editable(igniter, robot) do
      {:ok, {_igniter, _source, zipper}} = ProjectModule.find_module(igniter, robot)

      case Igniter.Code.Module.move_to_use(module_body(zipper), BB) do
        {:ok, use} -> use_options_editable(use)
        :error -> {:error, "doesn't `use BB` itself"}
      end
    end

    defp use_options_editable(use) do
      case Function.move_to_nth_argument(use, 1) do
        {:ok, options} ->
          cond do
            not CodeList.list?(options) -> {:error, "names its `use BB` options some other way"}
            extensions_list?(options) -> :ok
            true -> {:error, "names its extensions some other way than a list"}
          end

        :error ->
          :ok
      end
    end

    defp extensions_list?(options) do
      case CodeKeyword.get_key(options, :extensions) do
        {:ok, extensions} -> CodeList.list?(extensions)
        :error -> true
      end
    end

    defp module_body(zipper) do
      case Common.move_to_do_block(zipper) do
        {:ok, body} -> body
        :error -> zipper
      end
    end

    defp add_section(igniter, robot, opts) do
      if declares_dashboard?(igniter, robot),
        do: {igniter, :declared},
        else: {write_section(igniter, robot, opts), :added}
    end

    defp declares_dashboard?(igniter, robot) do
      match?(
        {:ok, _igniter, _module, _dashboard},
        Spark.Igniter.find(igniter, robot, fn _module, body ->
          Function.move_to_function_call_in_current_scope(body, :dashboard, 1)
        end)
      )
    end

    defp skip(igniter, robot, opts, reason),
      do: {Igniter.add_warning(igniter, manual(robot, opts, reason)), :skipped}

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
