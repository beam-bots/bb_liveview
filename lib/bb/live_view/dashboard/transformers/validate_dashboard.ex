# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Dashboard.Transformers.ValidateDashboard do
  @moduledoc """
  Checks a robot's `dashboard` section against the rest of the robot.

  A screen's panels must suit its layout, and every joint, command, sensor and
  parameter group a panel names must exist. A panel module's options must
  suit its `options_schema/0`, if it has one and can be loaded while the
  robot compiles.

  This is a transformer rather than a verifier because Spark reports verifier
  errors as warnings and compiles the module anyway. It runs after
  `BB.Dsl.DefaultNameTransformer`, which names the joints that don't name
  themselves.
  """

  use Spark.Dsl.Transformer

  alias BB.Dsl.{Bridge, Command, Joint, Link, ParamGroup}
  alias BB.LiveView.Dashboard.{Panel, Region, Screen}
  alias Spark.Dsl.{Entity, Transformer}
  alias Spark.Error.DslError

  @reserved_screens [:events]

  # Assigns the dashboard or `BB.LiveView.Panel` give every panel, which an
  # option of the same name would collide with.
  @reserved_options [:event, :id, :message, :messages, :module, :myself, :robot_module, :title]

  @impl true
  def after?(BB.Dsl.DefaultNameTransformer), do: true
  def after?(_), do: false

  @impl true
  def transform(dsl) do
    case Transformer.get_entities(dsl, [:dashboard]) do
      [] ->
        {:ok, dsl}

      screens ->
        robot = robot_names(dsl)

        screens
        |> duplicate_errors()
        |> Enum.concat(Enum.flat_map(screens, &screen_errors(&1, robot)))
        |> case do
          [] -> {:ok, dsl}
          [{screen, entity, message} | _] -> {:error, error(dsl, screen, entity, message)}
        end
    end
  end

  # Spark's own check for repeated names only warns, and a repeated screen's
  # tab could never be shown.
  defp duplicate_errors(screens) do
    {errors, _seen} =
      Enum.flat_map_reduce(screens, MapSet.new(), fn %Screen{name: name} = screen, seen ->
        if MapSet.member?(seen, name),
          do: {[{screen, screen, "there is already a screen named `#{inspect(name)}`"}], seen},
          else: {[], MapSet.put(seen, name)}
      end)

    errors
  end

  defp screen_errors(%Screen{name: name} = screen, _robot) when name in @reserved_screens,
    do: [{screen, screen, "`#{inspect(name)}` is reserved for the dashboard's own Events screen"}]

  defp screen_errors(%Screen{} = screen, robot),
    do:
      layout_errors(screen) ++
        Enum.flat_map(Screen.panels(screen), &panel_errors(screen, &1, robot))

  defp layout_errors(%Screen{layout: :grid, main: main, side: side} = screen)
       when not is_nil(main) or not is_nil(side),
       do: [{screen, screen, "a `:grid` screen holds panels directly, not `main` or `side`"}]

  defp layout_errors(%Screen{layout: :grid, panels: []} = screen),
    do: [{screen, screen, "a `:grid` screen needs at least one panel"}]

  defp layout_errors(%Screen{layout: :grid, panels: panels} = screen) do
    columns = Screen.columns(screen)

    for %Panel{span: {span, _rows}} = panel <- panels, span > columns do
      {screen, panel, "`span` is #{span} columns wide, but the screen has #{columns}"}
    end
  end

  defp layout_errors(%Screen{layout: :split, panels: [_ | _]} = screen),
    do: [
      {screen, screen,
       "a `:split` screen puts its panels in `main` and `side`; use `layout: :grid` to place them directly"}
    ]

  defp layout_errors(%Screen{layout: :split, main: nil, side: nil} = screen),
    do: [{screen, screen, "a `:split` screen needs a `main` or a `side` region"}]

  defp layout_errors(%Screen{layout: :split, columns: columns} = screen)
       when not is_nil(columns),
       do: [{screen, screen, "`columns` only applies to a `:grid` screen"}]

  defp layout_errors(%Screen{layout: :split, main: main, side: side} = screen) do
    empty_regions =
      for %Region{panels: [], region: region} = empty <- [main, side],
          do: {screen, empty, "`#{region}` needs at least one panel"}

    spans =
      screen
      |> Screen.panels()
      |> Enum.reject(&(&1.span == {1, 1}))
      |> Enum.map(&{screen, &1, "`span` only applies to panels on a `:grid` screen"})

    empty_regions ++ spans
  end

  defp panel_errors(screen, %Panel{type: :joints, joints: joints} = panel, robot),
    do: missing(screen, panel, joints, robot.joints, "movable joint")

  defp panel_errors(screen, %Panel{type: :commands, commands: commands} = panel, robot),
    do: missing(screen, panel, commands, robot.commands, "command")

  defp panel_errors(screen, %Panel{type: :camera, camera: camera} = panel, robot)
       when is_atom(camera) and not is_nil(camera),
       do: missing(screen, panel, [camera], robot.sensors, "sensor")

  defp panel_errors(screen, %Panel{type: :parameters, groups: groups} = panel, robot)
       when is_list(groups) do
    groups
    |> Enum.map(&List.wrap/1)
    |> Enum.reject(&MapSet.member?(robot.groups, &1))
    |> Enum.map(fn path ->
      {screen, panel, "no parameter group or bridge at `#{inspect(unwrap(path))}`"}
    end)
  end

  # A panel module from an application compiled after the robot, or defined
  # later in the same file, can't be loaded yet. Its options are checked
  # when the dashboard renders it instead.
  defp panel_errors(screen, %Panel{type: :custom, component: component} = panel, robot) do
    case Code.ensure_compiled(component) do
      {:module, _module} -> reserved_errors(screen, panel) ++ option_errors(screen, panel, robot)
      {:error, _reason} -> reserved_errors(screen, panel) ++ sensor_errors(screen, panel, robot)
    end
  end

  defp panel_errors(_screen, _panel, _robot), do: []

  defp reserved_errors(screen, %Panel{options: options} = panel) do
    for {key, _value} <- options, key in @reserved_options do
      {screen, panel, reserved_message(key)}
    end
  end

  defp reserved_message(:title),
    do:
      ~s|the dashboard sets a panel's `title`; write `panel {Module, options}, title: "..."` instead|

  defp reserved_message(key),
    do: "the dashboard gives every panel `#{key}`, so it can't be a panel module's option"

  defp option_errors(screen, %Panel{component: component, options: options} = panel, robot) do
    schema_errors =
      with true <- function_exported?(component, :options_schema, 0),
           {:error, error} <- Spark.Options.validate(options, component.options_schema()) do
        [{screen, panel, "#{inspect(component)}: #{Exception.message(error)}"}]
      else
        _valid -> []
      end

    schema_errors ++ sensor_errors(screen, panel, robot)
  end

  defp sensor_errors(screen, %Panel{options: options} = panel, robot) do
    case Keyword.fetch(options, :sensor) do
      {:ok, sensor} -> missing(screen, panel, [sensor], robot.sensors, "sensor")
      :error -> []
    end
  end

  defp missing(_screen, _panel, :all, _known, _kind), do: []

  defp missing(screen, panel, names, known, kind) do
    names
    |> Enum.reject(&MapSet.member?(known, &1))
    |> Enum.map(&{screen, panel, "the robot has no #{kind} named `#{inspect(&1)}`"})
  end

  defp unwrap([name]), do: name
  defp unwrap(path), do: path

  defp robot_names(dsl) do
    topology = Transformer.get_entities(dsl, [:topology])

    %{
      commands:
        dsl
        |> Transformer.get_entities([:commands])
        |> Enum.filter(&is_struct(&1, Command))
        |> MapSet.new(& &1.name),
      groups: dsl |> Transformer.get_entities([:parameters]) |> group_paths(),
      joints:
        topology
        |> Enum.flat_map(&joints/1)
        |> Enum.filter(&(&1.type in [:continuous, :prismatic, :revolute]))
        |> MapSet.new(& &1.name),
      sensors:
        dsl
        |> Transformer.get_entities([:sensors])
        |> Enum.concat(Enum.flat_map(topology, &nested_sensors/1))
        |> MapSet.new(& &1.name)
    }
  end

  defp joints(%Link{joints: joints}), do: Enum.flat_map(joints, &[&1 | joints(&1)])
  defp joints(%Joint{link: nil}), do: []
  defp joints(%Joint{link: link}), do: joints(link)
  defp joints(_entity), do: []

  defp nested_sensors(%Link{sensors: sensors, joints: joints}),
    do: sensors ++ Enum.flat_map(joints, &nested_sensors/1)

  defp nested_sensors(%Joint{sensors: sensors, link: link}),
    do: sensors ++ if(link, do: nested_sensors(link), else: [])

  defp nested_sensors(_entity), do: []

  defp group_paths(entities, prefix \\ []) do
    Enum.reduce(entities, MapSet.new(), fn
      %ParamGroup{name: name, groups: groups}, paths ->
        path = prefix ++ [name]
        paths |> MapSet.put(path) |> MapSet.union(group_paths(groups, path))

      %Bridge{name: name}, paths when prefix == [] ->
        MapSet.put(paths, [name])

      _param, paths ->
        paths
    end)
  end

  defp error(dsl, %Screen{name: screen}, entity, message) do
    DslError.exception(
      module: Transformer.get_persisted(dsl, :module),
      path: [:dashboard, :screen, screen],
      location: Entity.anno(entity),
      message: message
    )
  end
end
