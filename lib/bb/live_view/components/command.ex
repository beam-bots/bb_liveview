# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.Command do
  @moduledoc false

  # LiveComponent for running and cancelling robot commands.
  #
  # Commands are grouped by category. Each category shows how many of its
  # concurrency slots are in use, and each command shows whether it can run —
  # ready, running, waiting on a robot state, or blocked by another command in
  # its category — with one button to run or cancel it. A command that takes
  # arguments opens a form under its row. The outcome of the last command this
  # panel ran sits at the bottom.
  #
  # Pass `only:` a list of command names to show just those; the default is
  # `:all`.

  use Phoenix.LiveComponent

  alias BB.Dsl.Info, as: DslInfo
  alias BB.Robot.Runtime, as: RobotRuntime

  @impl Phoenix.LiveComponent
  def mount(socket) do
    {:ok,
     assign(socket,
       title: "Commands",
       only: :all,
       commands: [],
       category_limits: %{},
       category_order: [],
       running: [],
       state: :disarmed,
       collapsed: MapSet.new(),
       open_form: nil,
       form_values: %{},
       last: nil
     )}
  end

  @impl Phoenix.LiveComponent
  def update(%{event: {:state_changed, _state}}, socket) do
    {:ok, refresh(socket)}
  end

  def update(%{event: :commands_changed}, socket) do
    {:ok, refresh(socket)}
  end

  def update(%{event: {:command_result, {name, text}}}, socket) do
    {:ok, socket |> assign(:last, %{name: name, outcome: :ok, text: text}) |> refresh()}
  end

  def update(%{event: {:command_error, {name, text}}}, socket) do
    {:ok, socket |> assign(:last, %{name: name, outcome: :error, text: text}) |> refresh()}
  end

  def update(%{robot_module: robot_module} = assigns, socket) do
    socket =
      if socket.assigns[:robot_module] != robot_module do
        initialize_for_robot(socket, robot_module)
      else
        socket
      end

    {:ok, assign(socket, assigns)}
  end

  def update(assigns, socket) do
    {:ok, assign(socket, assigns)}
  end

  @impl Phoenix.LiveComponent
  def render(assigns) do
    assigns = assign(assigns, :groups, groups(assigns))

    ~H"""
    <div class="bb-command">
      <div class="bb-panel-header">
        <h2 class="bb-panel-title">{@title}</h2>
        <span class="bb-panel-actions bb-command-summary" data-role="commands-summary">
          {summary(@running)}
        </span>
      </div>

      <div class="bb-panel-body">
        <div :if={@groups == []} class="bb-empty-state">
          <p class="bb-empty-state-message">No commands available</p>
        </div>

        <div
          :for={group <- @groups}
          class="bb-command-category"
          data-role="command-category"
          data-category={group.name}
        >
          <button
            :if={show_categories?(@groups)}
            type="button"
            class="bb-command-category-toggle"
            aria-expanded={to_string(group.expanded)}
            phx-click="toggle_category"
            phx-value-category={group.name}
            phx-target={@myself}
          >
            <span class="bb-command-caret" aria-hidden="true">
              {if group.expanded, do: "▾", else: "▸"}
            </span>
            <span class="bb-command-category-name">{humanise(group.name)}</span>
            <span class="bb-command-slots" aria-hidden="true">
              <span
                :for={slot <- 1..group.limit}
                class="bb-command-slot"
                data-filled={to_string(slot <= group.used)}
              />
            </span>
            <span class="bb-command-capacity" data-role="command-capacity">
              {capacity(group)}
            </span>
          </button>

          <div
            :if={group.expanded}
            class={["bb-command-list", show_categories?(@groups) && "bb-command-list-nested"]}
          >
            <%= for row <- group.rows do %>
              <div
                class="bb-command-row"
                data-role="command"
                data-command={row.command.name}
                data-status={status_name(row.status)}
              >
                <div class="bb-command-text">
                  <span class="bb-command-name">{row.command.name}</span>
                  <span class="bb-command-status" data-role="command-status">
                    <.status id={@id} row={row} />
                  </span>
                </div>

                <.action myself={@myself} row={row} open?={@open_form == row.command.name} />
              </div>

              <form
                :if={@open_form == row.command.name}
                class="bb-command-form"
                data-role="command-form"
                phx-submit="execute"
                phx-target={@myself}
              >
                <input type="hidden" name="command" value={row.command.name} />

                <label :for={arg <- row.command.arguments} class="bb-command-field">
                  <span class="bb-command-field-name">
                    {arg.name}
                    <span :if={arg.required} class="bb-command-required" aria-label="required">
                      *
                    </span>
                  </span>
                  {render_input(arg, Map.get(@form_values, row.command.name, %{}))}
                  <span :if={arg.doc} class="bb-command-field-doc">{arg.doc}</span>
                </label>

                <div class="bb-command-form-actions">
                  <button
                    type="submit"
                    class="bb-button bb-button-primary"
                    disabled={row.status != :ready}
                  >
                    Run
                  </button>
                </div>
              </form>
            <% end %>
          </div>
        </div>
      </div>

      <div :if={@last} class="bb-command-footer">
        <div class="bb-command-last" data-role="last-result" data-outcome={@last.outcome}>
          {@last.name} · {@last.text}
        </div>
      </div>
    </div>
    """
  end

  @impl Phoenix.LiveComponent
  def handle_event("toggle_category", %{"category" => category}, socket) do
    category = String.to_existing_atom(category)
    collapsed = socket.assigns.collapsed

    collapsed =
      if MapSet.member?(collapsed, category),
        do: MapSet.delete(collapsed, category),
        else: MapSet.put(collapsed, category)

    {:noreply, assign(socket, :collapsed, collapsed)}
  end

  def handle_event("toggle_form", %{"command" => command}, socket) do
    command = String.to_existing_atom(command)
    open_form = if socket.assigns.open_form == command, do: nil, else: command
    {:noreply, assign(socket, :open_form, open_form)}
  end

  def handle_event("execute", %{"command" => cmd_name} = params, socket) do
    execute_command(socket, String.to_existing_atom(cmd_name), Map.get(params, "args", %{}))
  end

  def handle_event("cancel", %{"execution-id" => execution_id}, socket) do
    BB.Command.cancel(socket.assigns.robot_module, execution_id)
    {:noreply, refresh(socket)}
  end

  attr(:id, :string, required: true)
  attr(:row, :map, required: true)

  defp status(%{row: %{status: {:running, entry}}} = assigns) do
    assigns = assign(assigns, :entry, entry)

    ~H"""
    Running ·
    <span
      id={"#{@id}-elapsed-#{@entry.execution_id}"}
      phx-hook="Elapsed"
      phx-update="ignore"
      data-since={DateTime.to_iso8601(@entry.started_at)}
    >
      {Calendar.strftime(@entry.started_at, "%H:%M:%S")}
    </span>
    """
  end

  defp status(%{row: %{status: :requires, command: command}} = assigns) do
    assigns = assign(assigns, :states, Enum.join(command.allowed_states, " or "))

    ~H"""
    Requires {@states}
    """
  end

  defp status(%{row: %{status: {:blocked, other}, command: command}} = assigns) do
    assigns = assign(assigns, other: other.name, category: command.category)

    ~H"""
    Blocked · {@other} is using {@category}
    """
  end

  defp status(%{row: %{command: %{arguments: []}}} = assigns) do
    ~H"""
    Ready
    """
  end

  defp status(assigns) do
    ~H"""
    Ready · takes arguments
    """
  end

  attr(:myself, :any, required: true)
  attr(:row, :map, required: true)
  attr(:open?, :boolean, required: true)

  defp action(%{row: %{status: {:running, entry}}} = assigns) do
    assigns = assign(assigns, :entry, entry)

    ~H"""
    <button
      type="button"
      class="bb-button bb-command-cancel"
      phx-click="cancel"
      phx-value-execution-id={@entry.execution_id}
      phx-target={@myself}
    >
      Cancel
    </button>
    """
  end

  defp action(%{open?: true} = assigns) do
    ~H"""
    <button
      type="button"
      class="bb-button bb-button-outline"
      aria-expanded="true"
      phx-click="toggle_form"
      phx-value-command={@row.command.name}
      phx-target={@myself}
    >
      Close
    </button>
    """
  end

  defp action(%{row: %{status: :ready, command: %{arguments: []}}} = assigns) do
    ~H"""
    <button
      type="button"
      class="bb-button bb-button-primary"
      phx-click="execute"
      phx-value-command={@row.command.name}
      phx-target={@myself}
    >
      Run
    </button>
    """
  end

  defp action(%{row: %{status: :ready}} = assigns) do
    ~H"""
    <button
      type="button"
      class="bb-button bb-button-primary"
      aria-expanded="false"
      phx-click="toggle_form"
      phx-value-command={@row.command.name}
      phx-target={@myself}
    >
      Run
    </button>
    """
  end

  defp action(assigns) do
    ~H"""
    <button type="button" class="bb-button" disabled>Run</button>
    """
  end

  defp initialize_for_robot(socket, robot_module) do
    if valid_robot?(robot_module) do
      categories = DslInfo.categories(robot_module)

      socket
      |> assign(:robot_module, robot_module)
      |> assign(:commands, discover_commands(robot_module))
      |> assign(:category_order, category_order(categories))
      |> assign(:category_limits, DslInfo.category_limits(robot_module))
      |> refresh()
    else
      assign(socket, :robot_module, robot_module)
    end
  end

  # The default category holds whatever wasn't given one, so it reads best
  # after the categories the robot names.
  defp category_order(categories) do
    {default, named} = Enum.split_with(categories, &(&1.name == :default))
    Enum.map(named ++ default, & &1.name)
  end

  # Read straight from the robot's registry rather than tracking what this
  # component started: an operator needs to stop commands kicked off by
  # automation, another dashboard, or a previous session too.
  defp refresh(socket) do
    robot_module = socket.assigns[:robot_module]

    if valid_robot?(robot_module) do
      assign(socket, running: list_running(robot_module), state: current_state(robot_module))
    else
      socket
    end
  end

  defp list_running(robot_module) do
    robot_module
    |> BB.Command.list()
    |> Enum.sort_by(& &1.started_at, DateTime)
    |> Enum.map(&%{&1 | execution_id: BB.Command.encode_execution_id(&1.execution_id)})
  rescue
    ArgumentError -> []
  end

  # `BB.Robot.Runtime.state/1` reports `:executing` while an `:idle` robot runs
  # a command, but the runtime checks a command's `allowed_states` against the
  # operational state underneath, so that is what decides here too.
  defp current_state(robot_module) do
    case BB.Safety.state(robot_module) do
      :armed -> RobotRuntime.operational_state(robot_module)
      safety_state -> safety_state
    end
  rescue
    ArgumentError -> :disarmed
  catch
    :exit, _reason -> :disarmed
  end

  defp groups(assigns) do
    commands = visible_commands(assigns.commands, assigns.only)

    assigns.category_order
    |> Enum.map(fn category -> {category, Enum.filter(commands, &(&1.category == category))} end)
    |> Enum.reject(fn {_category, members} -> members == [] end)
    |> Enum.map(fn {category, members} -> group(category, members, assigns) end)
  end

  defp group(category, members, assigns) do
    running = Enum.filter(assigns.running, &(&1.category == category))
    limit = Map.get(assigns.category_limits, category, 1)

    %{
      name: category,
      limit: limit,
      used: min(length(running), limit),
      expanded: not MapSet.member?(assigns.collapsed, category),
      rows:
        Enum.map(members, &%{command: &1, status: command_status(&1, running, limit, assigns)})
    }
  end

  defp visible_commands(commands, :all), do: commands
  defp visible_commands(commands, only), do: Enum.filter(commands, &(&1.name in only))

  defp show_categories?([%{name: :default}]), do: false
  defp show_categories?(_groups), do: true

  defp command_status(command, running_in_category, limit, assigns) do
    {mine, others} = Enum.split_with(running_in_category, &(&1.name == command.name))

    cond do
      mine != [] -> {:running, hd(mine)}
      not allowed?(command, assigns.state) -> :requires
      blocked?(command, running_in_category, limit) -> {:blocked, hd(others)}
      true -> :ready
    end
  end

  defp allowed?(_command, state) when state in [:error, :disarming], do: false
  defp allowed?(command, state), do: state in command.allowed_states

  defp blocked?(command, running_in_category, limit) do
    length(running_in_category) >= limit and not preempts?(command)
  end

  defp preempts?(%{cancel: :*}), do: true
  defp preempts?(%{cancel: categories, category: category}), do: category in categories

  defp status_name({status, _detail}), do: status
  defp status_name(status), do: status

  defp summary([]), do: "Nothing running"
  defp summary(running), do: "#{length(running)} running"

  defp capacity(%{used: used, limit: 1}), do: "#{used} of 1 running · one at a time"

  defp capacity(%{used: used, limit: limit}),
    do: "#{used} of #{limit} running · up to #{limit} at once"

  defp humanise(category) do
    category
    |> Atom.to_string()
    |> String.replace("_", " ")
    |> String.capitalize()
  end

  defp render_input(arg, form_values) do
    value = Map.get(form_values, arg.name, arg.default)

    case arg.type do
      "boolean" ->
        assigns = %{arg: arg, checked: value == true or value == "true"}

        ~H"""
        <input
          type="checkbox"
          class="bb-command-checkbox"
          name={"args[#{@arg.name}]"}
          value="true"
          checked={@checked}
        />
        """

      "enum:" <> values_str ->
        values = parse_enum_values(values_str)
        assigns = %{arg: arg, values: values, value: value}

        ~H"""
        <select name={"args[#{@arg.name}]"} class="bb-select">
          <option :for={v <- @values} value={v} selected={v == @value}>{v}</option>
        </select>
        """

      type when type in ["integer", "float"] ->
        step = if type == "float", do: "0.01", else: "1"
        assigns = %{arg: arg, value: value, step: step}

        ~H"""
        <input type="number" name={"args[#{@arg.name}]"} value={@value} step={@step} class="bb-input" />
        """

      "atom" ->
        # Atom values render with the leading `:` so the submitted form value
        # round-trips back through `parse_value/1`'s atom branch and reaches
        # the handler as an actual atom. Without this, a `default: :foo`
        # initially renders as the bare string `"foo"`, the user submits a
        # bare string, and `is_atom/1` guards on the handler fail.
        assigns = %{arg: arg, value: atom_input_value(value)}

        ~H"""
        <input type="text" name={"args[#{@arg.name}]"} value={@value} class="bb-input" />
        """

      _ ->
        assigns = %{arg: arg, value: value}

        ~H"""
        <input type="text" name={"args[#{@arg.name}]"} value={@value} class="bb-input" />
        """
    end
  end

  defp atom_input_value(value) when is_atom(value) and not is_nil(value),
    do: ":" <> Atom.to_string(value)

  defp atom_input_value(":" <> _ = value), do: value

  defp atom_input_value(value) when is_binary(value) and byte_size(value) > 0,
    do: ":" <> value

  defp atom_input_value(_), do: ""

  defp parse_enum_values(values_str) do
    values_str
    |> String.trim_leading("[")
    |> String.trim_trailing("]")
    |> String.split(", ")
    |> Enum.map(&String.trim/1)
  end

  defp execute_command(socket, cmd_name, args) do
    if valid_robot?(socket.assigns.robot_module) do
      # Stash the submitted form values per-command so the form shows what the
      # user typed the next time it opens rather than reverting to declared
      # defaults. Keys come back from the form as strings; convert them to
      # atoms so render_input's `Map.get(form_values, arg.name, ...)` lookups
      # hit.
      args_by_atom_key = Map.new(args, fn {k, v} -> {String.to_existing_atom(k), v} end)
      form_values = Map.put(socket.assigns.form_values, cmd_name, args_by_atom_key)
      socket = assign(socket, form_values: form_values, open_form: nil)

      case RobotRuntime.execute(socket.assigns.robot_module, cmd_name, parse_args(args)) do
        {:ok, pid} ->
          await_command(socket, cmd_name, pid)
          {:noreply, refresh(socket)}

        {:error, reason} ->
          last = %{name: cmd_name, outcome: :error, text: format_reason(reason)}
          {:noreply, socket |> assign(:last, last) |> refresh()}
      end
    else
      last = %{name: cmd_name, outcome: :error, text: "No valid robot connected"}
      {:noreply, assign(socket, :last, last)}
    end
  end

  defp format_reason(reason) when is_exception(reason), do: Exception.message(reason)
  defp format_reason(reason), do: inspect({:error, reason})

  defp parse_args(args) do
    Map.new(args, fn {k, v} -> {String.to_existing_atom(k), parse_value(v)} end)
  end

  # Await with `:infinity` rather than a UI-side deadline: a continuous command
  # only returns when it stops or is cancelled, and the command's own DSL
  # `timeout` already bounds runaways. The user-facing escape hatch is the
  # Cancel button, which stops the command and resolves this await.
  defp await_command(socket, cmd_name, pid) do
    liveview_pid = socket.root_pid
    component_id = socket.assigns.id

    Task.start(fn ->
      outcome = BB.Command.await(pid, :infinity)
      notify_command_complete(liveview_pid, component_id, cmd_name, outcome)
    end)
  end

  defp notify_command_complete(liveview_pid, component_id, cmd_name, {:ok, result, _metadata}),
    do: notify_command_complete(liveview_pid, component_id, cmd_name, {:ok, result})

  defp notify_command_complete(liveview_pid, component_id, cmd_name, {status, _} = outcome) do
    send(liveview_pid, {:command_complete, component_id, {status, {cmd_name, inspect(outcome)}}})
  end

  defp parse_value("true"), do: true
  defp parse_value("false"), do: false

  defp parse_value(":" <> rest = value) when byte_size(rest) > 0 do
    String.to_existing_atom(rest)
  rescue
    ArgumentError -> value
  end

  defp parse_value(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} ->
        int

      _ ->
        case Float.parse(value) do
          {float, ""} -> float
          _ -> value
        end
    end
  end

  defp parse_value(value), do: value

  defp discover_commands(robot_module) do
    robot_module
    |> DslInfo.commands()
    |> Enum.filter(&is_struct(&1, BB.Dsl.Command))
    |> Enum.map(&format_command/1)
    |> Enum.sort_by(& &1.name)
  end

  defp format_command(cmd) do
    %{
      name: cmd.name,
      category: cmd.category || :default,
      cancel: cmd.cancel,
      allowed_states: cmd.allowed_states,
      arguments: Enum.map(cmd.arguments, &format_argument/1)
    }
  end

  defp format_argument(arg) do
    %{
      name: arg.name,
      type: format_type(arg.type),
      required: arg.required,
      default: arg.default,
      doc: arg.doc
    }
  end

  defp format_type(type) when is_atom(type), do: Atom.to_string(type)
  defp format_type({:in, values}), do: "enum:#{inspect(values)}"
  defp format_type(type), do: inspect(type)

  defp valid_robot?(robot_module) when is_atom(robot_module) do
    function_exported?(robot_module, :robot, 0) and
      function_exported?(robot_module, :spark_dsl_config, 0)
  end

  defp valid_robot?(_), do: false
end
