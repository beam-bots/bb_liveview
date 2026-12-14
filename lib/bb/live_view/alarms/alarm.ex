# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Alarms.Alarm do
  @moduledoc """
  One active alarm, as the dashboard shows it.

  An alarm id is an atom, its type, or a tuple of the type and arguments:
  `{MyRobot.Alarms.CameraStalled, :rear_left}` is a `CameraStalled` alarm
  about `:rear_left`. `name` is the type's last segment and `argument` the
  rest, joined. Alarmist accepts any tuple as an id; one that doesn't start
  with an atom has no `type`, and is named by the whole id.

  `set_at` is when it was set, or `nil` for an alarm already set when the
  dashboard subscribed: Alarmist's snapshot doesn't say when those were.
  """

  defstruct [:id, :type, :name, :argument, :description, :level, :set_at]

  @type id :: atom() | tuple()

  @type t :: %__MODULE__{
          id: id(),
          type: atom() | nil,
          name: String.t(),
          argument: String.t() | nil,
          description: String.t() | nil,
          level: Logger.level(),
          set_at: DateTime.t() | nil
        }

  @max_description 300

  @doc "Builds an alarm from its id, description, level and set time."
  @spec new(id(), term(), Logger.level(), DateTime.t() | nil) :: t()
  def new(id, description, level, set_at) do
    {type, name, argument} = split_id(id)

    %__MODULE__{
      id: id,
      type: type,
      name: name,
      argument: argument,
      description: describe(description),
      level: level,
      set_at: set_at
    }
  end

  @doc "Whether the alarm's type is a module beneath `robot`."
  @spec belongs_to?(t(), module()) :: boolean()
  def belongs_to?(%__MODULE__{type: nil}, _robot), do: false

  def belongs_to?(%__MODULE__{type: type}, robot),
    do: String.starts_with?(Atom.to_string(type), Atom.to_string(robot) <> ".")

  defp split_id(id) when is_atom(id), do: {id, name(id), nil}

  defp split_id(id) when tuple_size(id) > 0 and is_atom(elem(id, 0)) do
    [type | arguments] = Tuple.to_list(id)
    {type, name(type), argument(arguments)}
  end

  defp split_id(id), do: {nil, format_term(id), nil}

  defp name(type) do
    case Atom.to_string(type) do
      "Elixir." <> _module -> type |> Module.split() |> List.last()
      erlang -> erlang
    end
  end

  defp argument([]), do: nil
  defp argument(arguments), do: Enum.map_join(arguments, ", ", &format_term/1)

  # Descriptions can be anything. Empty ones (os_mon's are `[]`) say nothing.
  defp describe(nil), do: nil
  defp describe([]), do: nil
  defp describe(""), do: nil

  defp describe(description),
    do: description |> format_term() |> String.slice(0, @max_description)

  defp format_term(term) when is_binary(term) do
    if String.printable?(term), do: term, else: inspect(term)
  end

  defp format_term(term) when is_atom(term), do: Atom.to_string(term)

  defp format_term(term) when is_list(term) do
    if List.ascii_printable?(term), do: List.to_string(term), else: inspect(term, limit: 10)
  end

  defp format_term(term), do: inspect(term, limit: 10)
end
