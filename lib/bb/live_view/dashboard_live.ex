# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.DashboardLive do
  @moduledoc false

  # The dashboard page: a status strip (the robot, its connection, a tab per
  # screen, the running commands and the safety pill) over the chosen screen.
  # The screen is part of the URL (`?screen=tune`), so it can be linked to and
  # survives a reload.
  #
  # Only the chosen screen's panels are rendered. This process subscribes to
  # the robot and forwards each message to the panels that are on screen.
  #
  # Panels that watch topics are handed the newest message on each, batched
  # to their refresh rate. Which topics each watches, and what is waiting for
  # it, is kept in the socket's private state rather than its assigns, so a
  # message nobody is shown doesn't cause a render.

  use Phoenix.LiveView, layout: {BB.LiveView.Layouts, :app}

  import BB.LiveView.Components

  alias BB.LiveView.Alarms
  alias BB.LiveView.Camera
  alias BB.LiveView.Components.Alarms, as: AlarmsPanel
  alias BB.LiveView.Components.Cameras
  alias BB.LiveView.Components.Command
  alias BB.LiveView.Components.Drive
  alias BB.LiveView.Components.EventStream
  alias BB.LiveView.Components.JointControl
  alias BB.LiveView.Components.Parameters
  alias BB.LiveView.Components.RunningCommands
  alias BB.LiveView.Components.Safety
  alias BB.LiveView.Components.Visualisation
  alias BB.LiveView.Dashboard
  alias BB.LiveView.Dashboard.{Panel, Screen}
  alias BB.Robot.Runtime

  @joint_state_throttle_ms 33

  @modules %{
    alarms: AlarmsPanel,
    camera: Cameras,
    commands: Command,
    drive: Drive,
    event_stream: EventStream,
    joints: JointControl,
    parameters: Parameters,
    visualisation: Visualisation
  }

  @titles %{
    alarms: "Alarms",
    camera: "Camera",
    commands: "Commands",
    drive: "Drive",
    event_stream: "Events",
    joints: "Joints",
    parameters: "Parameters",
    visualisation: "3D view"
  }

  # Lifecycle events a camera publishes on the ordinary sensor topic. Frames
  # never appear here — only the fact that capture started or stopped — so
  # seeing one means the camera list is stale, not that there are pixels to
  # render.
  @camera_events [
    BB.Message.Camera.BeginCapture,
    BB.Message.Camera.EndCapture
  ]

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    robot_module = socket.assigns.robot_module

    socket =
      socket
      |> assign(:robot_name, get_robot_name(robot_module))
      |> assign(:connected, connected?(socket))
      |> assign(:loading, true)
      |> assign(:screens, [])
      |> assign(:screen, nil)
      |> assign(:requested_screen, nil)
      |> assign(:panels, [])
      |> assign(:viewport, %{})
      |> assign(:alarms, nil)
      |> assign_new(:ice_servers, fn -> [] end)
      |> put_watches(%{})
      |> put_private(:bb_joint_positions, %{})
      |> put_private(:bb_joint_flush_scheduled?, false)

    socket =
      if connected?(socket) do
        subscribe_to_robot(robot_module)
        send(self(), :load_robot_data)
        subscribe_to_alarms(socket)
      else
        socket
      end

    {:ok, socket}
  end

  @impl Phoenix.LiveView
  def handle_params(params, _uri, socket) do
    {:noreply, socket |> assign(:requested_screen, params["screen"]) |> change_screen()}
  end

  @impl Phoenix.LiveView
  def handle_event("select_view", %{"panel" => panel_id}, socket) do
    {:noreply, select_view(socket, panel_id)}
  end

  @impl Phoenix.LiveView
  def handle_info(:load_robot_data, socket) do
    robot = socket.assigns.robot_module

    screens =
      Dashboard.screens(robot,
        alarms?: socket.assigns.alarms != nil,
        cameras?: Camera.discover(robot) != [],
        parameters?: has_parameters?(robot)
      )

    {:noreply, socket |> assign(loading: false, screens: screens) |> change_screen()}
  end

  def handle_info({:show_screen, %Screen{} = screen}, socket) do
    {:noreply, show_screen(socket, screen)}
  end

  def handle_info({:bb, [:state_machine], %BB.Message{} = message}, socket) do
    send_update(Safety, id: "safety", event: :state_changed)
    send_update(RunningCommands, id: "running-commands", event: :commands_changed)

    armed = armed?(socket.assigns.robot_module)

    socket
    |> send_panels(JointControl, {:armed_changed, armed})
    |> send_panels(Drive, {:armed_changed, armed})
    |> send_panels(Command, {:state_changed, robot_state(socket.assigns.robot_module)})
    |> send_panels(EventStream, {:new_message, [:state_machine], message})
    |> deliver([:state_machine], message)
    |> noreply()
  end

  def handle_info(
        {:bb, [:sensor | _rest] = path, %BB.Message{payload: %module{}} = message},
        socket
      )
      when module in @camera_events do
    socket
    |> send_panels(Cameras, :cameras_changed)
    |> send_panels(EventStream, {:new_message, path, message})
    |> deliver(path, message)
    |> noreply()
  end

  def handle_info(
        {:bb, [:sensor | _rest] = path,
         %BB.Message{payload: %BB.Message.Sensor.JointState{} = js} = message},
        socket
      ) do
    # Each joint's estimator publishes its own single-joint JointState on its
    # own topic. Accumulate them into one running pose so a flush updates every
    # joint together — pushing only the latest single message per throttle
    # window makes the visualisation update one joint at a time and look jerky.
    # The pose is private state, so a message causes no render of its own.
    positions = js.names |> Enum.zip(js.positions) |> Map.new()

    socket
    |> put_private(:bb_joint_positions, Map.merge(socket.private.bb_joint_positions, positions))
    |> schedule_joint_state_flush()
    |> send_panels(EventStream, {:new_message, path, message})
    |> deliver(path, message)
    |> noreply()
  end

  def handle_info(:flush_joint_state, socket) do
    positions = socket.private.bb_joint_positions

    socket
    |> send_panels(JointControl, {:positions_updated, positions})
    |> send_panels(Visualisation, {:positions_updated, positions})
    |> put_private(:bb_joint_flush_scheduled?, false)
    |> noreply()
  end

  def handle_info(
        {:bb, [:param | path], %BB.Message{payload: %BB.Parameter.Changed{} = changed} = message},
        socket
      ) do
    socket
    |> send_panels(Parameters, {:parameter_changed, path, changed.new_value})
    |> send_panels(EventStream, {:new_message, [:param | path], message})
    |> deliver([:param | path], message)
    |> noreply()
  end

  def handle_info({:bb, [:command | _] = path, %BB.Message{} = message}, socket) do
    send_update(RunningCommands, id: "running-commands", event: :commands_changed)

    socket
    |> send_panels(Command, :commands_changed)
    |> send_panels(EventStream, {:new_message, path, message})
    |> deliver(path, message)
    |> noreply()
  end

  def handle_info({:bb, path, %BB.Message{} = message}, socket) do
    socket
    |> send_panels(EventStream, {:new_message, path, message})
    |> deliver(path, message)
    |> noreply()
  end

  # A panel says what it watches each time it is updated, by a message that
  # can arrive after its screen has gone and `show_screen/2` has forgotten
  # its watch. Only a panel still on screen is watched, or the dashboard
  # would hand messages to a component that no longer exists, for as long as
  # the page stays open.
  def handle_info({BB.LiveView.Panel, :watch, id, target, {topics, interval}}, socket) do
    case watches(socket) do
      %{^id => %{target: ^target, topics: ^topics, interval: ^interval}} ->
        {:noreply, socket}

      watches ->
        if id in on_screen(socket.assigns.panels) do
          watch = %{target: target, topics: topics, interval: interval, pending: [], flush: nil}
          {:noreply, put_watches(socket, Map.put(watches, id, watch))}
        else
          {:noreply, socket}
        end
    end
  end

  # Each scheduled flush carries its own reference, so one left over from a
  # watch that has since been replaced or forgotten does nothing.
  def handle_info({BB.LiveView.Panel, :flush, id, flush}, socket) do
    case watches(socket) do
      %{^id => %{flush: ^flush} = watch} ->
        send_update(watch.target, event: {:messages, Enum.reverse(watch.pending)})
        watch = %{watch | pending: [], flush: nil}
        {:noreply, put_watches(socket, Map.put(watches(socket), id, watch))}

      _watches ->
        {:noreply, socket}
    end
  end

  # Direct notification from JointControl for immediate visualisation update
  def handle_info({:joint_position_changed, positions}, socket) do
    send_panels(socket, Visualisation, {:positions_updated, positions})

    {:noreply, socket}
  end

  # Command completion notification from Task
  def handle_info({:command_complete, component_id, {:ok, result}}, socket) do
    if panel_rendered?(socket, component_id),
      do: send_update(Command, id: component_id, event: {:command_result, result})

    {:noreply, socket}
  end

  def handle_info({:command_complete, component_id, {:error, reason}}, socket) do
    if panel_rendered?(socket, component_id),
      do: send_update(Command, id: component_id, event: {:command_error, reason})

    {:noreply, socket}
  end

  # The camera streams the Cameras panels watch from this process send it
  # their signalling and their end. What those messages look like is the
  # camera implementation's business, so they are recognised by asking it.
  # Alarm changes, likewise, are recognised by asking `Alarms`.
  def handle_info(message, socket) do
    case Alarms.event(message) do
      nil ->
        if Camera.stream_message?(message) do
          send_panels(socket, Cameras, {:stream_message, message})
        end

        {:noreply, socket}

      change ->
        {:noreply, update(socket, :alarms, &Alarms.apply_event(&1, change))}
    end
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="bb-shell">
      <header class="bb-status-strip">
        <div class="bb-brand">
          <img class="bb-brand-logo" src={BB.LiveView.Plugs.Static.asset_path("logo.svg")} alt="" />
          <div class="bb-brand-text">
            <span class={["bb-connection-status", @connected && "connected"]}>
              <span class="bb-status-indicator"></span>
              {if @connected, do: "Online", else: "Connecting"}
            </span>
            <h1 class="bb-dashboard-title">{@robot_name}</h1>
          </div>
        </div>

        <nav :if={@screens != []} class="bb-screen-tabs" aria-label="Screens">
          <.link
            :for={screen <- @screens}
            patch={"?screen=#{screen.name}"}
            class="bb-segment bb-screen-tab"
            data-role="screen-tab"
            data-screen={screen.name}
            aria-current={if @screen && @screen.name == screen.name, do: "page"}
          >
            {Screen.title(screen)}
          </.link>
        </nav>

        <div class="bb-status-spacer"></div>

        <AlarmsPanel.status :if={@alarms} alarms={@alarms} />
        <.live_component module={RunningCommands} id="running-commands" robot_module={@robot_module} />
        <.live_component module={Safety} id="safety" robot_module={@robot_module} />

        <button
          type="button"
          id="bb-theme-toggle"
          class="bb-theme-toggle"
          phx-hook="ThemeToggle"
          title="Switch between light and dark"
          aria-label="Switch between light and dark"
        >
          <span class="bb-theme-toggle-icon"></span>
        </button>
      </header>

      <div :if={@loading} class="bb-dashboard-loading">
        <.spinner />
        <p>Loading robot data...</p>
      </div>

      <main
        :if={@screen}
        class={["bb-screen", "bb-screen-#{@screen.layout}"]}
        data-role="screen"
        data-screen={@screen.name}
        style={@screen.layout == :grid && "--bb-columns: #{Screen.columns(@screen)}"}
      >
        <%= if @screen.layout == :grid do %>
          <.screen_panel
            :for={instance <- @panels}
            instance={instance}
            robot_module={@robot_module}
            alarms={@alarms}
            ice_servers={@ice_servers}
            style={"grid-column: span #{elem(instance.panel.span, 0)}; grid-row: span #{elem(instance.panel.span, 1)}"}
          />
        <% else %>
          <section :if={main_panels(@panels) != []} class="bb-region-main">
            <div
              :if={length(main_panels(@panels)) > 1}
              class="bb-segmented bb-viewport-tabs"
              role="tablist"
              aria-label="View"
            >
              <button
                :for={instance <- main_panels(@panels)}
                type="button"
                role="tab"
                id={"bb-view-tab-#{instance.id}"}
                class="bb-segment"
                data-role="view-tab"
                data-panel={instance.id}
                aria-selected={to_string(@viewport[@screen.name] == instance.id)}
                aria-controls={"bb-view-panel-#{instance.id}"}
                phx-click="select_view"
                phx-value-panel={instance.id}
              >
                {instance.title}
              </button>
            </div>

            <div
              :for={instance <- main_panels(@panels)}
              id={"bb-view-panel-#{instance.id}"}
              class="bb-viewport-panel"
              role={if length(main_panels(@panels)) > 1, do: "tabpanel"}
              aria-labelledby={if length(main_panels(@panels)) > 1, do: "bb-view-tab-#{instance.id}"}
              hidden={not instance.rendered?}
            >
              <.screen_panel
                :if={instance.rendered? or instance.module == Cameras}
                instance={instance}
                robot_module={@robot_module}
                alarms={@alarms}
                ice_servers={@ice_servers}
              />
            </div>
          </section>

          <aside :if={side_panels(@panels) != []} class="bb-region-side">
            <.screen_panel
              :for={instance <- side_panels(@panels)}
              instance={instance}
              robot_module={@robot_module}
              alarms={@alarms}
              ice_servers={@ice_servers}
            />
          </aside>
        <% end %>
      </main>
    </div>
    """
  end

  attr(:instance, :map, required: true)
  attr(:robot_module, :atom, required: true)
  attr(:alarms, :any, required: true)
  attr(:ice_servers, :list, required: true)
  attr(:style, :string, default: nil)

  defp screen_panel(%{instance: %{problem: problem}} = assigns) when is_binary(problem) do
    ~H"""
    <section class="bb-panel" style={@style} data-role="panel" data-panel={@instance.id}>
      <.panel title={@instance.title}>
        <.error_message message={@instance.problem} />
      </.panel>
    </section>
    """
  end

  defp screen_panel(assigns) do
    ~H"""
    <section class="bb-panel" style={@style} data-role="panel" data-panel={@instance.id}>
      <.live_component
        module={@instance.module}
        id={@instance.id}
        title={@instance.title}
        robot_module={@robot_module}
        {panel_assigns(@instance, assigns)}
      />
    </section>
    """
  end

  defp panel_assigns(%{panel: %Panel{type: :camera, camera: camera}} = instance, assigns),
    do: [only: camera, ice_servers: assigns.ice_servers, visible: instance.rendered?]

  defp panel_assigns(%{panel: panel}, assigns), do: panel_assigns(panel, assigns)

  defp panel_assigns(%Panel{type: :alarms}, assigns), do: [alarms: assigns.alarms]

  defp panel_assigns(%Panel{type: :commands, commands: commands}, _assigns),
    do: [only: commands]

  defp panel_assigns(%Panel{type: :custom, options: options}, _assigns), do: options

  defp panel_assigns(%Panel{type: :drive} = panel, _assigns), do: [drive: panel]

  defp panel_assigns(%Panel{type: :event_stream, filter: filter}, _assigns),
    do: [filter: filter]

  defp panel_assigns(%Panel{type: :joints, joints: joints}, _assigns), do: [only: joints]

  defp panel_assigns(%Panel{type: :parameters, groups: groups}, _assigns),
    do: [only: groups]

  defp panel_assigns(%Panel{}, _assigns), do: []

  defp main_panels(panels), do: Enum.filter(panels, &(&1.region == :main))
  defp side_panels(panels), do: Enum.filter(panels, &(&1.region == :side))

  # Picks the requested screen once the screens are known. A Cameras panel
  # owns its watches and has no callback when it is removed, so before leaving
  # a screen with cameras on it they are told they're hidden — which stops
  # their watches — and the new screen is shown once that has happened.
  defp change_screen(%{assigns: %{screens: []}} = socket), do: socket

  defp change_screen(socket) do
    %{screens: screens, screen: current, requested_screen: requested} = socket.assigns
    screen = Enum.find(screens, hd(screens), &(Atom.to_string(&1.name) == requested))

    cond do
      current == screen ->
        socket

      Enum.any?(socket.assigns.panels, &(&1.module == Cameras)) ->
        send_panels(socket, Cameras, nil, visible: false)
        send(self(), {:show_screen, screen})
        socket

      true ->
        show_screen(socket, screen)
    end
  end

  defp show_screen(socket, screen) do
    socket
    |> assign(:screen, screen)
    |> put_watches(%{})
    |> assign_panels()
  end

  defp select_view(socket, panel_id) do
    %{screen: screen, panels: panels, viewport: viewport} = socket.assigns

    if Enum.any?(main_panels(panels), &(&1.id == panel_id)) do
      socket
      |> assign(:viewport, Map.put(viewport, screen.name, panel_id))
      |> assign_panels()
    else
      socket
    end
  end

  # Only the chosen panel in `main` is rendered, except a Cameras panel,
  # which stays rendered with `visible: false` so that it can stop its
  # watches.
  defp assign_panels(socket) do
    %{screen: screen, viewport: viewport} = socket.assigns
    instances = instances(screen)
    main_ids = instances |> main_panels() |> Enum.map(& &1.id)

    selected =
      if viewport[screen.name] in main_ids,
        do: viewport[screen.name],
        else: List.first(main_ids)

    instances =
      Enum.map(instances, fn instance ->
        %{instance | rendered?: instance.region != :main or instance.id == selected}
      end)

    socket
    |> assign(panels: instances, viewport: Map.put(viewport, screen.name, selected))
    |> put_watches(Map.take(watches(socket), on_screen(instances)))
  end

  defp on_screen(instances) do
    for instance <- instances, instance.rendered? or instance.module == Cameras, do: instance.id
  end

  defp instances(%Screen{name: screen_name} = screen) do
    regions =
      case screen do
        %Screen{layout: :grid, panels: panels} -> Enum.map(panels, &{:grid, &1})
        %Screen{main: main, side: side} -> region(main, :main) ++ region(side, :side)
      end

    {instances, _counts} =
      Enum.map_reduce(regions, %{}, fn {region, panel}, counts ->
        count = Map.get(counts, panel.type, 0) + 1
        suffix = if count == 1, do: "", else: "-#{count}"

        {panel, problem} = check_options(panel)

        instance = %{
          id: "#{screen_name}-#{panel.type}#{suffix}",
          module: Map.get(@modules, panel.type, panel.component),
          panel: panel,
          problem: problem,
          region: region,
          rendered?: true,
          title: panel.title || default_title(panel)
        }

        {instance, Map.put(counts, panel.type, count)}
      end)

    instances
  end

  defp region(region, name), do: region |> Screen.region_panels() |> Enum.map(&{name, &1})

  # Compiling the robot checks a panel module's options when it can, but the
  # module may not have been available then, or may have changed since. A
  # panel that can't be shown says why, rather than taking the dashboard
  # down with it.
  defp check_options(%Panel{type: :custom, component: component, options: options} = panel) do
    cond do
      not Code.ensure_loaded?(component) ->
        {panel, "#{inspect(component)} isn't available."}

      not function_exported?(component, :options_schema, 0) ->
        {panel, nil}

      true ->
        case Spark.Options.validate(options, component.options_schema()) do
          {:ok, options} -> {%{panel | options: options}, nil}
          {:error, error} -> {panel, "#{inspect(component)}: #{Exception.message(error)}"}
        end
    end
  end

  defp check_options(panel), do: {panel, nil}

  defp default_title(%Panel{type: :camera, camera: camera})
       when is_atom(camera) and not is_nil(camera),
       do: Camera.label(%{name: camera})

  defp default_title(%Panel{type: :custom, component: component}),
    do: component |> Module.split() |> List.last()

  defp default_title(%Panel{type: type}), do: Map.fetch!(@titles, type)

  defp panel_rendered?(socket, id),
    do: Enum.any?(socket.assigns.panels, &(&1.id == id and &1.rendered?))

  # `send_update/3` to a component that isn't rendered is an error rather
  # than a no-op, so updates only go to the panels on screen.
  defp send_panels(socket, module, event, extra \\ []) do
    for %{module: ^module, rendered?: rendered?, id: id} = instance <- socket.assigns.panels,
        rendered? or module == Cameras do
      assigns = if event, do: [id: id, event: event], else: [id: id]
      send_update(instance.module, assigns ++ extra)
    end

    socket
  end

  # Hands `message` to every panel watching a topic it was published under:
  # at once for a panel with no refresh rate, otherwise with the next batch,
  # which keeps only the newest message on each path.
  defp deliver(socket, path, message) do
    watches = watches(socket)

    case for({id, watch} <- watches, watching?(watch, path), do: id) do
      [] ->
        socket

      ids ->
        updated = Map.new(ids, &{&1, receive_message(&1, Map.fetch!(watches, &1), path, message)})
        put_watches(socket, Map.merge(watches, updated))
    end
  end

  defp watching?(watch, path), do: Enum.any?(watch.topics, &List.starts_with?(path, &1))

  defp receive_message(_id, %{interval: nil} = watch, path, message) do
    send_update(watch.target, event: {:messages, [{path, message}]})
    watch
  end

  defp receive_message(id, watch, path, message) do
    pending = [{path, message} | List.keydelete(watch.pending, path, 0)]

    if watch.flush do
      %{watch | pending: pending}
    else
      flush = make_ref()
      Process.send_after(self(), {BB.LiveView.Panel, :flush, id, flush}, watch.interval)
      %{watch | pending: pending, flush: flush}
    end
  end

  defp watches(socket), do: socket.private.bb_watches
  defp put_watches(socket, watches), do: put_private(socket, :bb_watches, watches)

  defp noreply(socket), do: {:noreply, socket}

  defp armed?(robot) do
    valid_robot?(robot) and BB.Safety.armed?(robot)
  rescue
    ArgumentError -> false
  end

  defp robot_state(robot) do
    Runtime.state(robot)
  catch
    :exit, _reason -> :disarmed
  end

  defp has_parameters?(robot) do
    valid_robot?(robot) and BB.Parameter.list(robot) != []
  rescue
    ArgumentError -> false
  end

  defp get_robot_name(robot_module) do
    robot_module
    |> Module.split()
    |> List.last()
  end

  defp schedule_joint_state_flush(%{private: %{bb_joint_flush_scheduled?: true}} = socket),
    do: socket

  defp schedule_joint_state_flush(socket) do
    Process.send_after(self(), :flush_joint_state, @joint_state_throttle_ms)
    put_private(socket, :bb_joint_flush_scheduled?, true)
  end

  defp subscribe_to_robot(robot_module) do
    if valid_robot?(robot_module) do
      try do
        BB.subscribe(robot_module, [:state_machine])
        BB.subscribe(robot_module, [:sensor])
        BB.subscribe(robot_module, [:param])
        BB.subscribe(robot_module, [:command])
      rescue
        ArgumentError -> :ok
      end
    end
  end

  defp subscribe_to_alarms(socket) do
    case Alarms.subscribe() do
      {:ok, alarms} -> assign(socket, :alarms, alarms)
      :unavailable -> socket
    end
  end

  defp valid_robot?(robot_module) when is_atom(robot_module) do
    function_exported?(robot_module, :robot, 0) and
      function_exported?(robot_module, :spark_dsl_config, 0)
  end

  defp valid_robot?(_), do: false
end
