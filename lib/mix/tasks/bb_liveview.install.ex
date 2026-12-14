# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.BbLiveview.Install do
    @shortdoc "Installs BB.LiveView dashboard into a Phoenix project"
    @moduledoc """
    #{@shortdoc}

    Imports the package's formatter rules, gives the robot a `dashboard`
    section, mounts the BB dashboard inside your Phoenix router, and adds a
    `Plug.Static` to your endpoint that serves the dashboard's assets from
    `/__bb_assets__/`. Running it again changes nothing: a router that
    already has a `bb_dashboard` for the robot, at any path, is left as it
    is.

    The `dashboard` section adds `BB.LiveView.Dashboard` to the robot's
    extensions and declares two screens to start from: **Operate**, with the
    3D view and cameras beside commands and joints, and **Tune**, with the
    parameter editor. A robot that already has a `dashboard` section is left
    as it is.

    Driving needs functions only you can write, so there is no drive panel
    unless you ask for one with `--drive`. That adds a `drive` panel beside
    Operate's commands and generates `{Robot}.Drive`, whose `tick/3` and
    `stop/1` do nothing until you fill them in; see `BB.LiveView.Drive`.

    If the project has no Phoenix router yet, the installer composes the
    minimal set of `phx_install` sub-tasks needed to support a LiveView
    dashboard — `phx.install.core`, `phx.install.endpoint`,
    `phx.install.router`, `phx.install.live`, `phx.install.assets`. It
    deliberately skips ecto, mailer, gettext, page, dashboard, heroicons, and
    components — robotics projects rarely want them, and `bb_liveview` brings
    its own UI assets.

    ## Example

    ```bash
    mix igniter.install bb_liveview
    mix igniter.install bb_liveview --path /robot --robot MyApp.Arm
    mix igniter.install bb_liveview --drive
    ```

    ## Options

    * `--robot` - The robot module (defaults to `{AppPrefix}.Robot`).
    * `--path` - URL path to mount the dashboard at (default `/`).
    * `--drive` - Add a `drive` panel and generate a `{Robot}.Drive` module
      for it to call.
    * `--auto-phoenix` - When Phoenix is missing, install it without prompting.
    """

    use Igniter.Mix.Task

    alias Igniter.Code.{Common, Function}
    alias Igniter.Libs.Phoenix
    alias Igniter.Project.{Formatter, Module}
    alias Sourceror.Zipper

    @bb_assets_path "/__bb_assets__"

    @drive_module_body ~S'''
    @moduledoc """
    Drives the robot from the dashboard's `drive` panel.

    While a drive key is held, the panel calls `tick/3` several times a
    second with a throttle and a turn, each between -1.0 and 1.0, with turn
    positive to the left. When they are all let go, it calls `stop/1`.

    Ticks come from the browser, so they stop arriving if it hangs or loses
    its connection, and `stop/1` may then never be called. Have `tick/3`
    leave the robot moving only for a few ticks' worth, so that it stops by
    itself when the ticks do. See `BB.LiveView.Drive`.
    """

    @doc "Moves the robot at `throttle` and `turn`, briefly."
    @spec tick(module(), float(), float()) :: :ok
    def tick(_robot, _throttle, _turn), do: :ok

    @doc "Stops the robot."
    @spec stop(module()) :: :ok
    def stop(_robot), do: :ok
    '''

    @phoenix_subtasks [
      "phx.install.core",
      "phx.install.endpoint",
      "phx.install.router",
      # `phx.install.live` composes `phx.install.html` for us.
      "phx.install.live",
      "phx.install.assets"
    ]

    @impl Igniter.Mix.Task
    def info(_argv, _parent) do
      %Igniter.Mix.Task.Info{
        composes: @phoenix_subtasks,
        # phx_install ships the phx.install.* tasks we compose when
        # bootstrapping Phoenix. We declare it via `adds_deps:` (not
        # `installs:`) so the dep lands in the consumer's mix.exs and gets
        # compiled before `igniter/1` runs — without auto-running the
        # opinionated `phx_install.install` orchestrator. Scoped to
        # dev/test to match the `mix igniter.new` default for `:igniter`.
        adds_deps: [{:phx_install, "~> 0.1", only: [:dev, :test], runtime: false}],
        schema: [robot: :string, path: :string, auto_phoenix: :boolean, drive: :boolean],
        aliases: [r: :robot]
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      options = igniter.args.options
      robot_module = BB.Igniter.robot_module(igniter)
      path = Keyword.get(options, :path, "/")
      auto_phoenix? = Keyword.get(options, :auto_phoenix, false)

      igniter =
        igniter
        |> Formatter.import_dep(:bb_liveview)
        |> add_dashboard(robot_module, Keyword.get(options, :drive, false))

      {igniter, router} = Phoenix.select_router(igniter)

      cond do
        router ->
          mount_dashboard(igniter, router, path, robot_module)

        auto_phoenix? or prompt_phoenix_install?() ->
          bootstrap_phoenix_then_mount(igniter, path, robot_module)

        true ->
          Igniter.add_notice(igniter, manual_snippet(path, robot_module))
      end
    end

    defp add_dashboard(igniter, robot_module, false) do
      case BB.LiveView.Igniter.add_dashboard(igniter, robot_module) do
        {igniter, :added} ->
          Igniter.add_notice(igniter, """
          bb_liveview gave #{inspect(robot_module)} a `dashboard` section to change as you
          like. To drive the robot from it, write a pair of drive functions and add a
          `drive` panel to a screen; see `BB.LiveView.Drive`.
          """)

        {igniter, _declared_or_skipped} ->
          igniter
      end
    end

    defp add_dashboard(igniter, robot_module, true) do
      drive_module = Elixir.Module.concat(robot_module, Drive)

      drive =
        "publish: {#{inspect(drive_module)}, :tick}, stop: {#{inspect(drive_module)}, :stop}"

      igniter = create_drive_module(igniter, drive_module)

      case BB.LiveView.Igniter.add_dashboard(igniter, robot_module, drive: drive) do
        {igniter, :added} ->
          Igniter.add_notice(igniter, """
          bb_liveview gave #{inspect(robot_module)} a `dashboard` section to change as you
          like, with a `drive` panel that calls #{inspect(drive_module)}. Its functions do
          nothing yet: fill them in to drive the robot.
          """)

        {igniter, :declared} ->
          if declares_drive?(igniter, robot_module),
            do: igniter,
            else: Igniter.add_warning(igniter, drive_by_hand(robot_module, drive))

        {igniter, :skipped} ->
          igniter
      end
    end

    defp declares_drive?(igniter, robot_module) do
      match?(
        {:ok, _igniter, _module, _drive},
        Spark.Igniter.find(igniter, robot_module, fn _module, body ->
          with {:ok, dashboard} <-
                 Function.move_to_function_call_in_current_scope(body, :dashboard, 1) do
            dashboard
            |> Zipper.subtree()
            |> Common.move_to(&Function.function_call?(&1, :drive))
          end
        end)
      )
    end

    defp drive_by_hand(robot_module, drive) do
      """
      bb_liveview could not add a `drive` panel to #{inspect(robot_module)}, which already
      has a `dashboard` section. Add this to a screen:

          drive #{drive}
      """
    end

    defp create_drive_module(igniter, drive_module) do
      case Module.module_exists(igniter, drive_module) do
        {true, igniter} -> igniter
        {false, igniter} -> Module.create_module(igniter, drive_module, @drive_module_body)
      end
    end

    defp mount_dashboard(igniter, router, path, robot_module) do
      igniter
      |> mount_in_router(router, path, robot_module)
      |> add_bb_assets_static_plug()
    end

    defp mount_in_router(igniter, router, path, robot_module) do
      if mounted?(igniter, router, robot_module) do
        igniter
      else
        contents = """
        import BB.LiveView.Router
        bb_dashboard #{inspect(path)}, robot: #{inspect(robot_module)}
        """

        Phoenix.append_to_scope(igniter, "/", contents,
          router: router,
          with_pipelines: [:browser]
        )
      end
    end

    defp mounted?(igniter, router, robot_module) do
      {:ok, {_igniter, _source, zipper}} = Module.find_module(igniter, router)

      match?(
        {:ok, _mount},
        Common.move_to(zipper, fn zipper ->
          Function.function_call?(zipper, :bb_dashboard, 2) and
            Function.argument_matches_predicate?(
              zipper,
              1,
              &keyword_equals?(&1, :robot, robot_module)
            )
        end)
      )
    end

    # Inserts `plug Plug.Static, at: "/__bb_assets__", from: {:bb_liveview,
    # "priv/static"}, gzip: false` into the consumer's endpoint, ahead of the
    # generic `plug Plug.Static`. Serving the bundled JS/CSS at the endpoint
    # level bypasses the router's `:browser` pipeline — otherwise Phoenix's
    # CSRF cross-origin script protection 403s any `<script>` load of
    # `dashboard.js`.
    defp add_bb_assets_static_plug(igniter) do
      endpoint_module = endpoint_module(igniter)

      case Module.find_and_update_module(igniter, endpoint_module, &maybe_insert_plug/1) do
        {:ok, igniter} ->
          igniter

        {:error, igniter} ->
          Igniter.add_warning(igniter, manual_endpoint_snippet(endpoint_module))
      end
    end

    defp maybe_insert_plug(zipper) do
      if bb_assets_plug_exists?(zipper) do
        {:ok, zipper}
      else
        insert_bb_assets_plug(zipper)
      end
    end

    defp manual_endpoint_snippet(endpoint_module) do
      """
      bb_liveview could not find #{inspect(endpoint_module)} to add the static
      plug for `#{@bb_assets_path}`. Add this to your endpoint manually, before
      your other `Plug.Static`:

          plug Plug.Static, at: "#{@bb_assets_path}", from: {:bb_liveview, "priv/static"}, gzip: false
      """
    end

    defp endpoint_module(igniter) do
      Elixir.Module.concat(Phoenix.web_module(igniter), Endpoint)
    end

    defp bb_assets_plug_exists?(zipper) do
      match?({:ok, _}, find_plug_static_for_path(zipper, @bb_assets_path))
    end

    defp insert_bb_assets_plug(zipper) do
      plug_code = """
      plug Plug.Static, at: "#{@bb_assets_path}", from: {:bb_liveview, "priv/static"}, gzip: false
      """

      case find_first_plug_static(zipper) do
        {:ok, target} -> {:ok, Common.add_code(target, plug_code, placement: :before)}
        :error -> {:ok, Common.add_code(zipper, plug_code)}
      end
    end

    defp find_plug_static_for_path(zipper, at_path) do
      Function.move_to_function_call_in_current_scope(zipper, :plug, [2], fn z ->
        Function.argument_equals?(z, 0, Plug.Static) and
          Function.argument_matches_predicate?(z, 1, &keyword_equals?(&1, :at, at_path))
      end)
    end

    defp find_first_plug_static(zipper) do
      Function.move_to_function_call_in_current_scope(zipper, :plug, [2], fn z ->
        Function.argument_equals?(z, 0, Plug.Static)
      end)
    end

    defp keyword_equals?(zipper, key, expected) do
      case Igniter.Code.Keyword.get_key(zipper, key) do
        {:ok, value_zipper} -> Common.nodes_equal?(value_zipper, expected)
        _ -> false
      end
    end

    defp prompt_phoenix_install? do
      Mix.shell().yes?("bb_liveview needs a Phoenix application. Set up a minimal one now?")
    end

    # Igniter only fetches dependencies before queued tasks, and the
    # `phx.install.*` tasks add Phoenix's dependencies without queueing any,
    # so without this `mix phx.server` fails straight after installing.
    defp bootstrap_phoenix_then_mount(igniter, path, robot_module) do
      igniter
      |> compose_phoenix_subtasks()
      |> mount_after_bootstrap(path, robot_module)
      |> Igniter.add_task("deps.get")
    end

    defp compose_phoenix_subtasks(igniter) do
      Enum.reduce(@phoenix_subtasks, igniter, fn task, igniter ->
        Igniter.compose_task(igniter, task)
      end)
    end

    defp mount_after_bootstrap(igniter, path, robot_module) do
      {igniter, router} = Phoenix.select_router(igniter)

      if router do
        mount_dashboard(igniter, router, path, robot_module)
      else
        igniter
        |> Igniter.add_warning(
          "phx_install did not produce a Phoenix router; mount the dashboard manually."
        )
        |> Igniter.add_notice(manual_snippet(path, robot_module))
      end
    end

    defp manual_snippet(path, robot_module) do
      """
      bb_liveview: this project has no Phoenix router. To mount the dashboard,
      add the following to your router inside the `:browser`-piped scope:

          import BB.LiveView.Router
          bb_dashboard #{inspect(path)}, robot: #{inspect(robot_module)}

      Then serve the dashboard's assets from your endpoint, before `Plug.Session`:

          plug Plug.Static, at: "#{@bb_assets_path}", from: {:bb_liveview, "priv/static"}, gzip: false
      """
    end
  end
else
  defmodule Mix.Tasks.BbLiveview.Install do
    @shortdoc "Installs BB.LiveView dashboard into a Phoenix project"
    @moduledoc false
    use Mix.Task

    def run(_argv) do
      Mix.shell().error("""
      The bb_liveview.install task requires igniter.

          mix igniter.install bb_liveview
      """)

      exit({:shutdown, 1})
    end
  end
end
