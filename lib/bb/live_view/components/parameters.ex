# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.Parameters do
  @moduledoc false

  # LiveComponent for viewing and editing robot parameters.
  #
  # Laid out in three columns:
  # - a tree of parameter groups, built from the parameters' paths, with each
  #   bridge's remote parameters as a group of their own, and a search over
  #   every group and parameter path;
  # - an editor for the chosen group, with an input suited to each parameter's
  #   type;
  # - the parameters changed since the panel mounted, each of which can be
  #   reverted, and which can be copied as DSL `param` lines.
  #
  # The `only` assign limits the panel to some groups: `:all`, or a list whose
  # entries are a top-level group or bridge name, or the path of a nested group.

  use Phoenix.LiveComponent

  alias BB.Dsl.Info, as: DslInfo
  alias BB.Parameter
  alias BB.Robot.Runtime, as: RobotRuntime

  @impl Phoenix.LiveComponent
  def mount(socket) do
    {:ok,
     assign(socket,
       baseline: %{},
       bridges: [],
       collapsed: MapSet.new(),
       entries: %{},
       error_message: nil,
       failed_bridges: MapSet.new(),
       only: :all,
       query: "",
       selected: nil
     )}
  end

  @impl Phoenix.LiveComponent
  def update(%{event: {:parameter_changed, path, new_value}}, socket) do
    {:ok, update(socket, :entries, &put_value(&1, {:local, path}, new_value))}
  end

  def update(%{robot_module: robot_module} = assigns, socket) do
    socket =
      if socket.assigns[:robot_module] != robot_module do
        initialize_for_robot(socket, robot_module, Map.get(assigns, :only, :all))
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
    assigns =
      assign(assigns,
        changes: changes(assigns.entries, assigns.baseline),
        editor_entries: editor_entries(assigns),
        group_rows: group_rows(assigns)
      )

    ~H"""
    <div class="bb-parameters" data-role="parameters">
      <div class="bb-panel-header">
        <h2 class="bb-panel-title">{@title}</h2>
        <div class="bb-panel-actions">
          <span class="bb-param-total" data-role="param-total">
            {count_label(map_size(@entries))}
          </span>
        </div>
      </div>

      <div class="bb-panel-body">
        <div :if={@error_message} class="bb-error-message" role="alert">
          <span class="bb-error-icon">!</span>
          <span>{@error_message}</span>
        </div>

        <div :if={@entries == %{} and @bridges == []} class="bb-empty-state">
          <p class="bb-empty-state-message">No parameters defined</p>
        </div>

        <div :if={@entries != %{} or @bridges != []} class="bb-param-layout">
          <section class="bb-param-section bb-param-groups" data-role="param-groups">
            <div class="bb-param-section-header">
              <h3 class="bb-param-section-title">Groups</h3>
            </div>

            <form
              id={"#{@id}-search"}
              class="bb-param-search"
              phx-change="search"
              phx-submit="search"
              phx-target={@myself}
            >
              <input
                type="search"
                name="query"
                value={@query}
                placeholder="Search groups and parameters"
                aria-label="Search groups and parameters"
                autocomplete="off"
                phx-debounce="100"
                class="bb-input"
              />
            </form>

            <ul class="bb-param-tree">
              <li
                :for={row <- @group_rows}
                class="bb-param-tree-row"
                style={"--bb-param-depth: #{row.depth}"}
                data-role="param-group"
                data-group={encode_group(row.id)}
              >
                <button
                  :if={row.expandable?}
                  type="button"
                  class="bb-param-caret"
                  aria-expanded={to_string(row.expanded?)}
                  aria-label={"Show or hide #{row.name}"}
                  data-role="param-group-toggle"
                  phx-click="toggle_group"
                  phx-target={@myself}
                  phx-value-group={encode_group(row.id)}
                >
                  {if row.expanded?, do: "▾", else: "▸"}
                </button>
                <span :if={not row.expandable?} class="bb-param-caret" aria-hidden="true"></span>
                <button
                  type="button"
                  class="bb-param-group-button"
                  aria-current={to_string(row.selectable? and row.id == @selected and @query == "")}
                  phx-click={if row.selectable?, do: "select_group", else: "toggle_group"}
                  phx-target={@myself}
                  phx-value-group={encode_group(row.id)}
                >
                  <span class="bb-param-group-name">{row.name}</span>
                  <span :if={row.remote?} class="bb-badge" data-role="param-remote">remote</span>
                  <span :if={row.edited > 0} class="bb-param-edited-count">
                    {row.edited} edited
                  </span>
                  <span class="bb-param-group-count">{row.count}</span>
                </button>
              </li>
            </ul>

            <p :if={@group_rows == []} class="bb-empty-state-message">
              No groups or parameters match.
            </p>
          </section>

          <section class="bb-param-section bb-param-editor" data-role="param-editor">
            <div class="bb-param-section-header">
              <h3 class="bb-param-section-title" data-role="param-editor-title">
                {editor_title(@query, @selected, length(@editor_entries))}
              </h3>
              <button
                :if={@query == "" and match?({:bridge, _}, @selected)}
                type="button"
                class="bb-button bb-button-outline bb-button-small"
                phx-click="refresh_remote"
                phx-target={@myself}
                phx-value-bridge={elem(@selected, 1)}
              >
                Refresh
              </button>
            </div>

            <div
              :if={@query == "" and bridge_failed?(@selected, @failed_bridges)}
              class="bb-param-error"
            >
              <p class="bb-error-text">Failed to load remote parameters</p>
            </div>

            <div :if={@editor_entries == [] and not bridge_failed?(@selected, @failed_bridges)}>
              <p class="bb-empty-state-message">No parameters in this group</p>
            </div>

            <div class="bb-param-list">
              <div
                :for={entry <- @editor_entries}
                class="bb-param-row"
                data-role="param-row"
                data-param={entry.path_str}
              >
                <div class="bb-param-info">
                  <span class="bb-param-name">
                    {entry.name}
                    <span :if={edited?(entry, @baseline)} class="bb-param-edited">edited</span>
                  </span>
                  <span class="bb-param-hint">{hint(entry, @query != "")}</span>
                  <span :if={entry.doc} class="bb-param-doc">{entry.doc}</span>
                </div>
                {render_param_input(assigns, entry)}
              </div>
            </div>
          </section>

          <section class="bb-param-section bb-param-changes" data-role="param-changes">
            <div class="bb-param-section-header">
              <h3 class="bb-param-section-title">Changes this session</h3>
              <div class="bb-panel-actions">
                <button
                  id={"#{@id}-copy-config"}
                  type="button"
                  class="bb-button bb-button-primary bb-button-small"
                  data-role="param-copy-config"
                  data-text={config_text(@changes)}
                  disabled={not Enum.any?(@changes, &(not &1.remote?))}
                  phx-hook="CopyText"
                >
                  Copy as config
                </button>
                <button
                  type="button"
                  class="bb-button bb-button-small"
                  data-role="param-revert-all"
                  disabled={@changes == []}
                  phx-click="revert_all"
                  phx-target={@myself}
                >
                  Revert all
                </button>
              </div>
            </div>

            <p :if={@changes == []} class="bb-empty-state-message">
              No parameters changed yet.
            </p>

            <ul class="bb-param-change-list">
              <li
                :for={entry <- @changes}
                class="bb-param-change"
                data-role="param-change"
                data-param={change_label(entry)}
              >
                <span class="bb-param-change-name">{change_label(entry)}</span>
                <span class="bb-param-change-values">
                  {format_value(Map.fetch!(@baseline, entry.key), entry.type)} →
                  <strong>{format_value(entry.value, entry.type)}</strong>
                </span>
                <button
                  type="button"
                  class="bb-button bb-button-small"
                  phx-click="revert"
                  phx-target={@myself}
                  phx-value-path={entry.path_str}
                  phx-value-remote={to_string(entry.remote?)}
                  phx-value-bridge={entry.bridge}
                >
                  Revert
                </button>
              </li>
            </ul>
          </section>
        </div>
      </div>
    </div>
    """
  end

  @impl Phoenix.LiveComponent
  def handle_event("select_group", %{"group" => group}, socket) do
    {:noreply, assign(socket, selected: decode_group(group), query: "")}
  end

  def handle_event("toggle_group", %{"group" => group}, socket) do
    group = decode_group(group)

    collapsed =
      if MapSet.member?(socket.assigns.collapsed, group),
        do: MapSet.delete(socket.assigns.collapsed, group),
        else: MapSet.put(socket.assigns.collapsed, group)

    {:noreply, assign(socket, :collapsed, collapsed)}
  end

  def handle_event("search", %{"query" => query}, socket) do
    {:noreply, assign(socket, :query, query)}
  end

  def handle_event("toggle_boolean", params, socket) do
    key = key_from_params(params)
    current_value = socket.assigns.entries |> Map.get(key, %{}) |> Map.get(:value)

    {:noreply, apply_parameter_change(socket, key, not (current_value == true))}
  end

  def handle_event("set_parameter", params, socket) do
    key = key_from_params(params)
    param_type = socket.assigns.entries |> Map.get(key, %{}) |> Map.get(:type, "string")

    {:noreply, apply_parameter_change(socket, key, parse_value(params["value"], param_type))}
  end

  def handle_event("revert", params, socket) do
    key = key_from_params(params)
    {:noreply, apply_parameter_change(socket, key, Map.fetch!(socket.assigns.baseline, key))}
  end

  def handle_event("revert_all", _params, socket) do
    {socket, refusals} =
      socket.assigns.entries
      |> changes(socket.assigns.baseline)
      |> Enum.reduce({socket, []}, &revert/2)

    message = if refusals != [], do: refusals |> Enum.reverse() |> Enum.join("; ")
    {:noreply, assign(socket, :error_message, message)}
  end

  def handle_event("refresh_remote", %{"bridge" => bridge_str}, socket) do
    bridge = String.to_existing_atom(bridge_str)

    entries =
      Map.reject(socket.assigns.entries, fn {_key, entry} -> entry.group == {:bridge, bridge} end)

    socket =
      case fetch_remote_params(socket.assigns.robot_module, bridge) do
        {:ok, remote} ->
          assign(socket,
            entries: Map.merge(entries, remote),
            baseline: Map.merge(values(remote), socket.assigns.baseline),
            failed_bridges: MapSet.delete(socket.assigns.failed_bridges, bridge)
          )

        :error ->
          assign(socket,
            entries: entries,
            failed_bridges: MapSet.put(socket.assigns.failed_bridges, bridge)
          )
      end

    {:noreply, socket}
  end

  defp initialize_for_robot(socket, robot_module, only) do
    case load_parameters(robot_module, only) do
      {:ok, entries, bridges, failed_bridges} ->
        assign(socket,
          baseline: values(entries),
          bridges: bridges,
          entries: entries,
          failed_bridges: failed_bridges,
          robot_module: robot_module,
          selected: first_group(entries, bridges)
        )

      :error ->
        assign(socket, :robot_module, robot_module)
    end
  end

  defp load_parameters(robot_module, only) do
    if valid_robot?(robot_module) do
      try do
        local = discover_local_parameters(robot_module, only)
        bridges = discover_bridges(robot_module, only)

        {remote, failed_bridges} =
          Enum.reduce(bridges, {%{}, MapSet.new()}, fn bridge, {remote, failed} ->
            case fetch_remote_params(robot_module, bridge) do
              {:ok, params} -> {Map.merge(remote, params), failed}
              :error -> {remote, MapSet.put(failed, bridge)}
            end
          end)

        {:ok, Map.merge(local, remote), bridges, failed_bridges}
      rescue
        ArgumentError -> :error
      end
    else
      :error
    end
  end

  defp put_value(entries, key, value) do
    case entries do
      %{^key => entry} -> Map.put(entries, key, %{entry | value: value})
      _not_shown -> entries
    end
  end

  defp values(entries), do: Map.new(entries, fn {key, entry} -> {key, entry.value} end)

  defp first_group(entries, bridges) do
    entries
    |> Map.values()
    |> Enum.map(& &1.group)
    |> Enum.concat(Enum.map(bridges, &{:bridge, &1}))
    |> Enum.min_by(&group_order/1, fn -> nil end)
  end

  # Group tree

  defp group_rows(%{query: query} = assigns) do
    case String.trim(query) do
      "" -> tree_rows(assigns)
      query -> search_rows(assigns, String.downcase(query))
    end
  end

  defp tree_rows(%{entries: entries, bridges: bridges, baseline: baseline, collapsed: collapsed}) do
    entry_list = Map.values(entries)
    local_groups = entry_list |> Enum.map(& &1.group) |> Enum.filter(&is_list/1) |> Enum.uniq()

    nodes =
      local_groups
      |> Enum.flat_map(&group_and_ancestors/1)
      |> Enum.uniq()
      |> Enum.sort_by(&group_order/1)

    local_rows =
      nodes
      |> Enum.reject(fn node -> Enum.any?(collapsed, &strictly_beneath?(node, &1)) end)
      |> Enum.map(fn node ->
        expandable? = node != [] and Enum.any?(nodes, &strictly_beneath?(&1, node))

        group_row(node, entry_list, baseline,
          depth: max(length(node) - 1, 0),
          expandable?: expandable?,
          expanded?: not MapSet.member?(collapsed, node),
          name: group_name(node),
          selectable?: node in local_groups
        )
      end)

    bridge_rows =
      Enum.map(bridges, fn bridge ->
        group_row({:bridge, bridge}, entry_list, baseline, name: Atom.to_string(bridge))
      end)

    local_rows ++ bridge_rows
  end

  defp search_rows(%{entries: entries, baseline: baseline}, query) do
    entry_list = Map.values(entries)
    matches = Enum.filter(entry_list, &matches?(&1, query))

    matches
    |> Enum.map(& &1.group)
    |> Enum.uniq()
    |> Enum.sort_by(&group_order/1)
    |> Enum.map(fn group ->
      group
      |> group_row(entry_list, baseline, name: group_label(group))
      |> Map.put(:count, Enum.count(matches, &(&1.group == group)))
    end)
  end

  defp group_row(id, entry_list, baseline, fields) do
    in_group = Enum.filter(entry_list, &in_group?(&1, id))

    Map.merge(
      %{
        count: length(in_group),
        depth: 0,
        edited: Enum.count(in_group, &edited?(&1, baseline)),
        expandable?: false,
        expanded?: true,
        id: id,
        remote?: match?({:bridge, _}, id),
        selectable?: true
      },
      Map.new(fields)
    )
  end

  defp group_and_ancestors([]), do: [[]]

  defp group_and_ancestors(group),
    do: Enum.map(1..length(group), &Enum.take(group, &1))

  defp in_group?(%{group: group}, []), do: group == []
  defp in_group?(%{group: group}, {:bridge, _} = id), do: group == id
  defp in_group?(%{group: group}, node) when is_list(group), do: starts_with?(group, node)
  defp in_group?(_entry, _node), do: false

  defp strictly_beneath?(path, prefix), do: path != prefix and starts_with?(path, prefix)

  defp starts_with?(_list, []), do: true
  defp starts_with?([segment | list], [segment | prefix]), do: starts_with?(list, prefix)
  defp starts_with?(_list, _prefix), do: false

  defp matches?(entry, query) do
    entry |> search_text() |> String.downcase() |> String.contains?(query)
  end

  defp search_text(%{remote?: true} = entry), do: change_label(entry)
  defp search_text(entry), do: entry.path_str

  defp group_order({:bridge, name}), do: {2, [name]}
  defp group_order([]), do: {1, []}
  defp group_order(group), do: {0, group}

  defp group_name([]), do: "general"
  defp group_name(group), do: group |> List.last() |> Atom.to_string()

  defp group_label({:bridge, name}), do: Atom.to_string(name)
  defp group_label([]), do: "general"
  defp group_label(group), do: Enum.map_join(group, " › ", &Atom.to_string/1)

  defp encode_group({:bridge, name}), do: "bridge:#{name}"
  defp encode_group(group), do: "local:" <> format_path_string(group)

  defp decode_group("bridge:" <> name), do: {:bridge, String.to_existing_atom(name)}
  defp decode_group("local:"), do: []
  defp decode_group("local:" <> path), do: parse_path(path)

  defp bridge_failed?({:bridge, bridge}, failed_bridges), do: bridge in failed_bridges
  defp bridge_failed?(_group, _failed_bridges), do: false

  # Editor

  defp editor_entries(%{entries: entries, query: query, selected: selected}) do
    case String.trim(query) do
      "" ->
        entries
        |> Map.values()
        |> Enum.filter(&(&1.group == selected))
        |> Enum.sort_by(& &1.name)

      query ->
        entries
        |> Map.values()
        |> Enum.filter(&matches?(&1, String.downcase(query)))
        |> Enum.sort_by(&{group_order(&1.group), &1.name})
    end
  end

  defp editor_title(query, selected, count) do
    case String.trim(query) do
      "" when is_nil(selected) -> "Parameters"
      "" -> group_label(selected)
      query -> "#{count} #{if count == 1, do: "match", else: "matches"} for “#{query}”"
    end
  end

  defp hint(entry, with_group?) do
    [
      with_group? && group_label(entry.group),
      type_label(entry.type),
      range_hint(entry),
      default_hint(entry)
    ]
    |> Enum.filter(& &1)
    |> Enum.join(" · ")
  end

  defp type_label("unit:" <> unit), do: unit
  defp type_label(type), do: type

  defp range_hint(%{min: min, max: max, type: type}) when not is_nil(min) and not is_nil(max) do
    {min, _unit} = magnitude_and_unit(min, type)
    {max, _unit} = magnitude_and_unit(max, type)
    "#{format_number(min)}–#{format_number(max)}"
  end

  defp range_hint(_entry), do: nil

  defp default_hint(%{default: nil}), do: nil
  defp default_hint(%{default: default, value: value}) when default == value, do: nil
  defp default_hint(%{default: default, type: type}), do: "default #{format_value(default, type)}"

  defp count_label(1), do: "1 param"
  defp count_label(count), do: "#{count} params"

  defp render_param_input(assigns, entry) do
    # These templates are rendered with the component's assigns, whose
    # `__changed__` only ever names the component's own assigns. A key added
    # with `Map.put` is missing from it, so LiveView treats `@value` and the
    # rest as unchanged and leaves them out of the diff: the inputs would keep
    # the value they were first rendered with. `assign/3` marks them changed.
    assigns =
      assigns
      |> assign(:param, entry)
      |> assign(:is_remote, entry.remote?)
      |> assign(:bridge_name, if(entry.remote?, do: Atom.to_string(entry.bridge), else: ""))
      |> assign(:path_str, entry.path_str)

    has_limits = entry.min != nil and entry.max != nil
    render_input_by_type(determine_input_type(entry.type, has_limits), assigns)
  end

  defp determine_input_type("boolean", _has_limits), do: :boolean
  defp determine_input_type("atom", _has_limits), do: :atom
  defp determine_input_type("float", true), do: :slider
  defp determine_input_type("float", false), do: :number
  defp determine_input_type("integer", true), do: :slider
  defp determine_input_type("integer", false), do: :number
  defp determine_input_type("unit:" <> _, true), do: :slider
  defp determine_input_type("unit:" <> _, false), do: :number
  defp determine_input_type(_, _has_limits), do: :text

  defp render_input_by_type(:boolean, assigns), do: render_boolean_input(assigns)
  defp render_input_by_type(:slider, assigns), do: render_slider_input(assigns)
  defp render_input_by_type(:number, assigns), do: render_number_input(assigns)
  defp render_input_by_type(:atom, assigns), do: render_atom_input(assigns)
  defp render_input_by_type(:text, assigns), do: render_text_input(assigns)

  defp render_boolean_input(assigns) do
    ~H"""
    <label class="bb-toggle bb-param-control">
      <input
        type="checkbox"
        checked={@param.value == true}
        aria-label={@param.name}
        phx-click="toggle_boolean"
        phx-target={@myself}
        phx-value-path={@path_str}
        phx-value-remote={to_string(@is_remote)}
        phx-value-bridge={@bridge_name}
      />
      <span class="bb-toggle-slider"></span>
    </label>
    """
  end

  defp render_slider_input(assigns) do
    {value, unit} = magnitude_and_unit(assigns.param.value, assigns.param.type)
    {min, _unit} = magnitude_and_unit(assigns.param.min, assigns.param.type)
    {max, _unit} = magnitude_and_unit(assigns.param.max, assigns.param.type)

    step = if assigns.param.type == "integer", do: "1", else: to_string((max - min) / 100)

    assigns =
      assigns
      |> assign(:step, step)
      |> assign(:unit, unit)
      |> assign(:min, min)
      |> assign(:max, max)
      |> assign(:value, value || 0)

    ~H"""
    <div class="bb-slider-input" id={"slider-#{@path_str}"}>
      <form
        id={"param-number-#{@path_str}"}
        class="bb-param-control bb-param-value"
        phx-change="set_parameter"
        phx-submit="set_parameter"
        phx-target={@myself}
      >
        <.param_identity path={@path_str} remote={@is_remote} bridge={@bridge_name} />
        <input
          type="number"
          name="value"
          min={@min}
          max={@max}
          step={@step}
          value={@value}
          aria-label={@param.name}
          phx-debounce="blur"
          class="bb-input"
        />
        <span :if={@unit} class="bb-unit-label">{@unit}</span>
      </form>
      <form
        id={"param-range-#{@path_str}"}
        class="bb-param-range"
        phx-change="set_parameter"
        phx-target={@myself}
      >
        <.param_identity path={@path_str} remote={@is_remote} bridge={@bridge_name} />
        <input
          type="range"
          name="value"
          min={@min}
          max={@max}
          step={@step}
          value={@value}
          aria-label={@param.name}
          phx-debounce="100"
          class="bb-slider"
        />
      </form>
    </div>
    """
  end

  defp render_number_input(assigns) do
    {value, unit} = magnitude_and_unit(assigns.param.value, assigns.param.type)
    step = if assigns.param.type == "integer", do: "1", else: "0.01"

    assigns =
      assigns
      |> assign(:step, step)
      |> assign(:unit, unit)
      |> assign(:value, value || 0)

    ~H"""
    <div class="bb-number-input bb-param-control">
      <form
        id={"param-number-#{@path_str}"}
        class="bb-param-value"
        phx-change="set_parameter"
        phx-submit="set_parameter"
        phx-target={@myself}
      >
        <.param_identity path={@path_str} remote={@is_remote} bridge={@bridge_name} />
        <input
          type="number"
          name="value"
          step={@step}
          value={@value}
          aria-label={@param.name}
          phx-debounce="blur"
          class="bb-input"
        />
        <span :if={@unit} class="bb-unit-label">{@unit}</span>
      </form>
    </div>
    """
  end

  defp render_atom_input(assigns) do
    display_value = if assigns.param.value, do: ":#{assigns.param.value}", else: ""
    assigns = assign(assigns, :display_value, display_value)

    ~H"""
    <form
      id={"param-atom-#{@path_str}"}
      class="bb-param-control bb-param-value"
      phx-change="set_parameter"
      phx-submit="set_parameter"
      phx-target={@myself}
    >
      <.param_identity path={@path_str} remote={@is_remote} bridge={@bridge_name} />
      <input
        type="text"
        name="value"
        value={@display_value}
        aria-label={@param.name}
        phx-debounce="blur"
        class="bb-input bb-atom-input"
      />
    </form>
    """
  end

  defp render_text_input(assigns) do
    ~H"""
    <form
      id={"param-text-#{@path_str}"}
      class="bb-param-control bb-param-value"
      phx-change="set_parameter"
      phx-submit="set_parameter"
      phx-target={@myself}
    >
      <.param_identity path={@path_str} remote={@is_remote} bridge={@bridge_name} />
      <input
        type="text"
        name="value"
        value={@param.value || ""}
        aria-label={@param.name}
        phx-debounce="blur"
        class="bb-input"
      />
    </form>
    """
  end

  # LiveView reads `phx-value-*` from the form for change and submit events, not
  # from the input that changed, so which parameter a form writes to has to
  # travel as form data.
  attr(:path, :string, required: true)
  attr(:remote, :boolean, required: true)
  attr(:bridge, :string, required: true)

  defp param_identity(assigns) do
    ~H"""
    <input type="hidden" name="path" value={@path} />
    <input type="hidden" name="remote" value={to_string(@remote)} />
    <input type="hidden" name="bridge" value={@bridge} />
    """
  end

  # A unit-typed parameter can hold any value compatible with its declared unit
  # — `BB.Parameter` stores whatever was written rather than converting — so the
  # magnitude is only comparable with the declared bounds once it has been
  # converted into the declared unit.
  defp magnitude_and_unit(nil, _type), do: {nil, nil}

  defp magnitude_and_unit(%Localize.Unit{} = value, "unit:" <> declared) do
    converted = in_unit(value, BB.Unit.unit_name(declared))
    {converted.value, converted.name}
  end

  defp magnitude_and_unit(%Localize.Unit{} = value, _type), do: {value.value, value.name}
  defp magnitude_and_unit(value, _type), do: {value, nil}

  defp in_unit(%Localize.Unit{name: name} = value, name), do: value

  defp in_unit(value, name) do
    case Localize.Unit.convert(value, name) do
      {:ok, converted} -> converted
      {:error, _reason} -> value
    end
  end

  # Changes

  defp changes(entries, baseline) do
    entries
    |> Map.values()
    |> Enum.filter(&edited?(&1, baseline))
    |> Enum.sort_by(&{group_order(&1.group), &1.name})
  end

  defp edited?(entry, baseline) do
    case Map.fetch(baseline, entry.key) do
      {:ok, value} -> value != entry.value
      :error -> false
    end
  end

  defp change_label(%{remote?: true} = entry), do: "#{entry.bridge}.#{entry.path_str}"
  defp change_label(entry), do: entry.path_str

  # Remote parameters belong to the system across the bridge, not to the
  # robot's DSL, so only local ones can be written out as `param` lines.
  defp config_text(changes) do
    changes
    |> Enum.reject(& &1.remote?)
    |> Enum.map_join("\n", fn %{key: {:local, path}} = entry ->
      "param #{inspect(List.last(path))}, default: #{literal(entry.value, entry.type)}"
    end)
  end

  defp literal(%Localize.Unit{} = value, type) do
    {magnitude, unit} = magnitude_and_unit(value, type)
    "~u(#{format_number(magnitude)} #{unit})"
  end

  defp literal(value, _type), do: inspect(value)

  defp format_value(nil, _type), do: "—"

  defp format_value(%Localize.Unit{} = value, type) do
    {magnitude, unit} = magnitude_and_unit(value, type)
    "#{format_number(magnitude)} #{unit}"
  end

  defp format_value(value, _type) when is_boolean(value), do: to_string(value)
  defp format_value(value, _type) when is_atom(value), do: inspect(value)
  defp format_value(value, _type) when is_number(value), do: format_number(value)
  defp format_value(value, _type) when is_binary(value), do: value
  defp format_value(value, _type), do: inspect(value)

  defp format_number(value) when is_float(value), do: :erlang.float_to_binary(value, [:short])
  defp format_number(value), do: to_string(value)

  # Writes

  defp key_from_params(%{"remote" => "true", "bridge" => bridge, "path" => id}),
    do: {:remote, String.to_existing_atom(bridge), id}

  defp key_from_params(%{"path" => path}), do: {:local, parse_path(path)}

  defp apply_parameter_change(socket, key, value) do
    case write(socket.assigns.robot_module, key, value) do
      :ok -> socket |> assign(:error_message, nil) |> remember_write(key, value)
      refused -> assign(socket, :error_message, refusal(refused))
    end
  end

  defp revert(entry, {socket, refusals}) do
    value = Map.fetch!(socket.assigns.baseline, entry.key)

    case write(socket.assigns.robot_module, entry.key, value) do
      :ok -> {remember_write(socket, entry.key, value), refusals}
      refused -> {socket, [refusal(refused) | refusals]}
    end
  end

  defp write(robot_module, {:local, path}, value), do: Parameter.set(robot_module, path, value)

  defp write(robot_module, {:remote, bridge, id}, value),
    do: Parameter.set_remote(robot_module, bridge, id, value)

  # A local write comes back as a change notification, which is what the
  # panel renders from. A bridge publishes nothing the dashboard hears, so an
  # accepted remote write is recorded here.
  defp remember_write(socket, {:local, _path}, _value), do: socket

  defp remember_write(socket, key, value),
    do: update(socket, :entries, &put_value(&1, key, value))

  defp refusal({:error, reason}) when is_exception(reason), do: Exception.message(reason)
  defp refusal({:error, reason}), do: inspect(reason)

  # Parameter discovery

  defp discover_local_parameters(robot_module, only) do
    robot_module
    |> Parameter.list()
    |> Enum.filter(fn {path, _meta} -> shown?(path, only) end)
    |> Map.new(fn {path, meta} ->
      {group, [name]} = Enum.split(path, -1)

      {{:local, path},
       %{
         bridge: nil,
         default: meta[:default],
         doc: meta[:doc],
         group: group,
         key: {:local, path},
         max: meta[:max],
         min: meta[:min],
         name: Atom.to_string(name),
         path_str: format_path_string(path),
         remote?: false,
         type: format_type(meta[:type]),
         value: meta[:value]
       }}
    end)
  end

  defp shown?(_path, :all), do: true
  defp shown?(path, only), do: Enum.any?(only, &strictly_beneath?(path, List.wrap(&1)))

  defp format_type(nil), do: "string"
  defp format_type(type) when is_atom(type), do: Atom.to_string(type)
  defp format_type({:unit, unit}), do: "unit:#{unit}"
  defp format_type(other), do: inspect(other)

  defp discover_bridges(robot_module, only) do
    simulation_mode = RobotRuntime.simulation_mode(robot_module)

    robot_module
    |> DslInfo.parameters()
    |> Enum.filter(&is_struct(&1, BB.Dsl.Bridge))
    |> Enum.reject(fn bridge -> simulation_mode != nil and bridge.simulation == :omit end)
    |> Enum.map(& &1.name)
    |> Enum.filter(&(only == :all or &1 in only))
    |> Enum.sort()
  end

  # Remote parameters are keyed by the id the bridge gave them, which is a
  # string of the remote system's choosing rather than a path.
  defp fetch_remote_params(robot_module, bridge) do
    case Parameter.list_remote(robot_module, bridge) do
      {:ok, params} ->
        {:ok,
         Map.new(params, fn p ->
           id = to_string(p[:id] || p["id"])

           {{:remote, bridge, id},
            %{
              bridge: bridge,
              default: nil,
              doc: p[:doc] || p["doc"],
              group: {:bridge, bridge},
              key: {:remote, bridge, id},
              max: p[:max] || p["max"],
              min: p[:min] || p["min"],
              name: id,
              path_str: id,
              remote?: true,
              type: format_type(p[:type] || p["type"]),
              value: p[:value] || p["value"]
            }}
         end)}

      {:error, _reason} ->
        :error
    end
  end

  defp format_path_string(path), do: Enum.map_join(path, ".", &Atom.to_string/1)

  defp parse_path(path_str) do
    path_str
    |> String.split(".")
    |> Enum.map(&String.to_existing_atom/1)
  end

  # Value parsing

  defp parse_value(value, "boolean"), do: value == true or value == "true"

  defp parse_value(value, "integer") do
    case Integer.parse(to_string(value)) do
      {int, _} -> int
      :error -> value
    end
  end

  defp parse_value(value, "float"), do: parse_float_value(value)

  defp parse_value(value, "unit:" <> declared) do
    with magnitude when is_number(magnitude) <- parse_float_value(value),
         {:ok, parsed} <- Localize.Unit.new(magnitude, BB.Unit.unit_name(declared)) do
      parsed
    else
      _ -> value
    end
  end

  defp parse_value(value, "atom") do
    name = value |> to_string() |> String.trim_leading(":")

    try do
      String.to_existing_atom(name)
    rescue
      # An atom the runtime has never heard of can't be a legal value for the
      # parameter either, so hand the text on and let the store refuse it.
      ArgumentError -> name
    end
  end

  defp parse_value(value, _type), do: value

  defp parse_float_value(value) do
    case Float.parse(to_string(value)) do
      {float, _} -> float
      :error -> value
    end
  end

  defp valid_robot?(robot_module) when is_atom(robot_module) do
    function_exported?(robot_module, :robot, 0) and
      function_exported?(robot_module, :spark_dsl_config, 0)
  end

  defp valid_robot?(_), do: false
end
