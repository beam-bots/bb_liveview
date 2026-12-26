# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.BbLiveview.Upgrade do
    @moduledoc """
    Upgrades a project's use of `bb_liveview`. Run through
    `mix igniter.upgrade bb_liveview`, which passes the versions upgraded
    from and to. Once the new version is already in `mix.lock`, run it
    through `mix igniter.apply_upgrades bb_liveview:<from>:<to>` instead.

    ## 0.7.0

    `bb_dashboard` no longer takes `:drive`; a `drive` panel in the robot's
    `dashboard` section takes its options instead. For each `bb_dashboard`
    in the project's routers that has `drive:`, the upgrader gives the robot
    the `dashboard` section `bb_liveview.install` writes, with the drive
    panel at the top of Operate's side region, removes `drive:` from the
    router, and imports `bb_liveview`'s formatter rules.

    It leaves the router as it is, and warns with what to change by hand,
    when it can't do that safely: the robot isn't a module in the project,
    doesn't `use BB` itself, names its extensions some other way than a
    list, or already has a `dashboard` section; `robot:`
    or `drive:` isn't written out literally; or the robot is mounted more
    than once with different drives.
    """

    use Igniter.Mix.Task

    alias BB.LiveView.Igniter, as: DashboardIgniter
    alias Igniter.Code.{Common, Function}
    alias Igniter.Code.Keyword, as: CodeKeyword
    alias Igniter.Libs.Phoenix
    alias Igniter.Project.Formatter
    alias Igniter.Project.Module, as: ProjectModule
    alias Sourceror.Zipper

    @impl Igniter.Mix.Task
    def info(_argv, _parent) do
      %Igniter.Mix.Task.Info{positional: [:from, :to]}
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      %{from: from, to: to} = igniter.args.positional
      upgrades = %{"0.7.0" => [&move_drive_into_dashboard/2]}

      Igniter.Upgrades.run(igniter, from, to, upgrades, custom_opts: igniter.args.options)
    end

    defp move_drive_into_dashboard(igniter, _opts) do
      {igniter, routers} = Phoenix.list_routers(igniter)
      {igniter, mounts} = drive_mounts(igniter, routers)

      {igniter, moved} =
        mounts
        |> Enum.group_by(& &1.robot)
        |> Enum.reduce({igniter, []}, fn {robot, mounts}, {igniter, moved} ->
          case move_drive(igniter, robot, mounts) do
            {igniter, :moved} -> {igniter, [robot | moved]}
            {igniter, :left} -> {igniter, moved}
          end
        end)

      routers
      |> Enum.reduce(igniter, &remove_drive(&2, &1, moved))
      |> report_moved(moved)
    end

    defp report_moved(igniter, []), do: igniter

    # The robot's new section is written without brackets, which `mix format`
    # keeps only with bb_liveview's formatter rules imported.
    defp report_moved(igniter, moved) do
      moved
      |> Enum.reduce(igniter, fn robot, igniter ->
        Igniter.add_notice(igniter, """
        bb_liveview: Moved `drive:` from `bb_dashboard` into a `drive` panel in
        #{inspect(robot)}'s `dashboard` section. A warning about `:drive` printed
        above came from compiling before the move.
        """)
      end)
      |> Formatter.import_dep(:bb_liveview)
    end

    # Each mount with `drive:` as `%{robot: module | nil, drive: code | nil}`,
    # `nil` where the router doesn't spell it out.
    defp drive_mounts(igniter, routers) do
      Enum.reduce(routers, {igniter, []}, fn router, {igniter, mounts} ->
        {:ok, {igniter, _source, zipper}} = ProjectModule.find_module(igniter, router)
        {igniter, mounts ++ mounts_in(zipper)}
      end)
    end

    defp mounts_in(zipper) do
      aliases = brace_aliases(zipper)

      {_zipper, found} =
        Zipper.traverse(zipper, [], fn zipper, found ->
          if drive_mount?(zipper),
            do: {zipper, [describe_mount(zipper, aliases) | found]},
            else: {zipper, found}
        end)

      Enum.reverse(found)
    end

    defp move_drive(igniter, nil, _mounts) do
      {Igniter.add_warning(igniter, """
       bb_liveview could not move `drive:` out of a `bb_dashboard` whose `robot:`
       isn't a module name. Remove `drive:` and add a `drive` panel with the same
       options to the robot's `dashboard` section; see `BB.LiveView.Drive`.
       """), :left}
    end

    defp move_drive(igniter, robot, mounts) do
      case Enum.uniq_by(mounts, & &1.drive) do
        [%{drive: nil}] ->
          {Igniter.add_warning(igniter, by_hand(robot, "its `drive:` isn't written out")), :left}

        [%{drive: drive}] ->
          add_drive_panel(igniter, robot, drive)

        _different ->
          {Igniter.add_warning(
             igniter,
             by_hand(robot, "it is mounted more than once with different drives")
           ), :left}
      end
    end

    defp add_drive_panel(igniter, robot, drive) do
      case DashboardIgniter.add_dashboard(igniter, robot, drive: drive) do
        {igniter, :added} ->
          {igniter, :moved}

        {igniter, :declared} ->
          {Igniter.add_warning(igniter, """
           bb_liveview could not move `drive:` into #{inspect(robot)}, which already
           has a `dashboard` section. Remove `drive:` from its `bb_dashboard` and add
           this to a screen:

               drive #{drive}
           """), :left}

        {igniter, :skipped} ->
          {igniter, :left}
      end
    end

    defp remove_drive(igniter, _router, []), do: igniter

    defp remove_drive(igniter, router, moved) do
      ProjectModule.find_and_update_module!(igniter, router, fn zipper ->
        aliases = brace_aliases(zipper)

        Common.update_all_matches(
          zipper,
          &(drive_mount?(&1) and describe_mount(&1, aliases).robot in moved),
          fn mount ->
            Function.update_nth_argument(mount, 1, &CodeKeyword.remove_keyword_key(&1, :drive))
          end
        )
      end)
    end

    defp drive_mount?(zipper) do
      Function.function_call?(zipper, :bb_dashboard, 2) and
        match?({:ok, _drive}, mount_option(zipper, :drive))
    end

    defp describe_mount(zipper, aliases) do
      %{robot: robot(zipper, aliases), drive: drive(zipper, aliases)}
    end

    defp robot(zipper, aliases) do
      with {:ok, robot} <- mount_option(zipper, :robot),
           {:ok, {:__aliases__, _meta, parts}} <- quoted(robot, aliases),
           true <- Enum.all?(parts, &is_atom/1) do
        Module.concat(parts)
      else
        _ -> nil
      end
    end

    # The drive's options as code to follow `drive `, or `nil` unless they
    # are a literal keyword list: anything else, such as a module attribute,
    # means nothing outside the router.
    defp drive(zipper, aliases) do
      with {:ok, drive} <- mount_option(zipper, :drive),
           {:ok, options} <- quoted(drive, aliases),
           true <- options != [] and Keyword.keyword?(options) and literal?(options) do
        Enum.map_join(options, ", ", fn {key, value} -> "#{key}: #{Macro.to_string(value)}" end)
      else
        _ -> nil
      end
    end

    # Plain Elixir AST for an option's value, with its aliases expanded:
    # Igniter's `expand_aliases/1` for `alias A.B` and `alias A.B, as: C`,
    # and `aliases` for the `alias A.{B, C}` it leaves alone.
    defp quoted(zipper, aliases) do
      with {:ok, quoted} <-
             zipper
             |> Common.expand_aliases()
             |> Zipper.node()
             |> Sourceror.to_string()
             |> Code.string_to_quoted() do
        {:ok, Macro.prewalk(quoted, &expand_brace_alias(&1, aliases))}
      end
    end

    defp expand_brace_alias({:__aliases__, meta, [first | rest]} = alias, aliases) do
      case aliases do
        %{^first => parts} -> {:__aliases__, meta, parts ++ rest}
        _ -> alias
      end
    end

    defp expand_brace_alias(node, _aliases), do: node

    # Every `alias A.{B, C.D}` in the module, as `%{B: [:A, :B], D: [:A, :C, :D]}`.
    defp brace_aliases(zipper) do
      {_zipper, aliases} =
        Zipper.traverse(zipper, %{}, fn zipper, aliases ->
          case Zipper.node(zipper) do
            {:alias, _meta, [{{:., _, [{:__aliases__, _, prefix}, :{}]}, _, children}]} ->
              {zipper, Enum.reduce(children, aliases, &put_brace_alias(&2, prefix, &1))}

            _node ->
              {zipper, aliases}
          end
        end)

      aliases
    end

    defp put_brace_alias(aliases, prefix, {:__aliases__, _meta, parts}),
      do: Map.put(aliases, List.last(parts), prefix ++ parts)

    defp put_brace_alias(aliases, _prefix, _child), do: aliases

    defp literal?(value) when is_number(value) or is_atom(value) or is_binary(value), do: true
    defp literal?(list) when is_list(list), do: Enum.all?(list, &literal?/1)
    defp literal?({:__aliases__, _meta, parts}), do: Enum.all?(parts, &is_atom/1)
    defp literal?({sign, _meta, [number]}) when sign in [:-, :+] and is_number(number), do: true
    defp literal?({:{}, _meta, elements}), do: Enum.all?(elements, &literal?/1)
    defp literal?({left, right}), do: literal?(left) and literal?(right)
    defp literal?(_value), do: false

    defp mount_option(zipper, key) do
      with {:ok, options} <- Function.move_to_nth_argument(zipper, 1) do
        CodeKeyword.get_key(options, key)
      end
    end

    defp by_hand(robot, reason) do
      """
      bb_liveview could not move `drive:` into #{inspect(robot)}, as #{reason}.
      Remove `drive:` from each `bb_dashboard` that mounts it and add a `drive`
      panel with the same options to the robot's `dashboard` section; see
      `BB.LiveView.Drive`.
      """
    end
  end
end
