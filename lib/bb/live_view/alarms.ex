# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Alarms do
  @moduledoc """
  The node's active alarms, for the dashboard to show, read from
  [Alarmist](https://hex.pm/packages/alarmist).

  Alarms are the OTP kind, set and cleared through SASL's `:alarm_handler`
  by whoever sets them: `os_mon`, a library, the application.
  They belong to the node rather than to a robot. Alarmist replaces SASL's
  default handler and keeps them, with a level for each, and adds the
  managed alarms it derives from others.

  Alarmist is an optional dependency. The dashboard only has an Alarms
  screen, and an alarm count in its status strip, while Alarmist's
  application is running. It is reached through `Module.concat/1`, so this
  module compiles without it.

  `subscribe/0` returns the alarms set now and has changes sent to the
  caller. Pass each message the caller receives to `event/1` to learn
  whether it is one, and what it changed; `apply_event/2` applies it to a
  list.

  Alarmist's events carry each alarm's level and the time it changed, but
  its snapshot, `Alarmist.get_alarms/1`, carries neither. Levels are
  recovered by asking `Alarmist.get_alarm_ids/1` for each level in turn; the
  set time of an alarm already set when the dashboard subscribes is unknown.
  """

  alias BB.LiveView.Alarms.Alarm

  @levels_most_severe_first [
    :emergency,
    :alert,
    :critical,
    :error,
    :warning,
    :notice,
    :info,
    :debug
  ]

  @doc "Whether Alarmist is running, so there are alarms to show."
  @spec available?() :: boolean()
  def available?, do: List.keymember?(Application.started_applications(), :alarmist, 0)

  @doc """
  Subscribe the caller to alarm changes, returning the alarms set now, or
  `:unavailable` when Alarmist isn't running.
  """
  @spec subscribe() :: {:ok, [Alarm.t()]} | :unavailable
  def subscribe do
    if available?() do
      alarmist().subscribe_all()
      levels = levels()

      {:ok,
       for {id, description} <- alarmist().get_alarms(level: :debug) do
         Alarm.new(id, description, Map.get(levels, id, :warning), nil)
       end}
    else
      :unavailable
    end
  end

  @doc "What `message` changed, if it is an alarm change; see `subscribe/0`."
  @spec event(term()) :: {:set, Alarm.t()} | {:clear, Alarm.id()} | nil
  def event(%{__struct__: struct} = message) do
    if struct == event_struct(), do: change(message)
  end

  def event(_message), do: nil

  @doc """
  Applies a change from `event/1` to a list of alarms. Setting an alarm that
  is already set replaces its description and level but keeps the time it
  was first set, which stays unknown for one set before the dashboard
  subscribed.
  """
  @spec apply_event([Alarm.t()], {:set, Alarm.t()} | {:clear, Alarm.id()}) :: [Alarm.t()]
  def apply_event(alarms, {:clear, id}), do: Enum.reject(alarms, &(&1.id == id))

  def apply_event(alarms, {:set, %Alarm{id: id} = alarm}) do
    case Enum.find(alarms, &(&1.id == id)) do
      nil ->
        [alarm | alarms]

      existing ->
        [%{alarm | set_at: existing.set_at} | List.delete(alarms, existing)]
    end
  end

  @doc """
  Sorts alarms for showing: the robot's own first, then the most severe,
  then the longest set.
  """
  @spec sort([Alarm.t()], module()) :: [Alarm.t()]
  def sort(alarms, robot) do
    Enum.sort_by(alarms, &{not Alarm.belongs_to?(&1, robot), rank(&1.level), set_at_key(&1)})
  end

  @doc "The most severe of `alarms`' levels, or `nil` if there are none."
  @spec worst_level([Alarm.t()]) :: Logger.level() | nil
  def worst_level([]), do: nil
  def worst_level(alarms), do: alarms |> Enum.min_by(&rank(&1.level)) |> Map.fetch!(:level)

  @doc "How the dashboard draws a level: `:critical`, `:warning` or `:notice`."
  @spec severity(Logger.level()) :: :critical | :warning | :notice
  def severity(level) when level in [:emergency, :alert, :critical, :error], do: :critical
  def severity(:warning), do: :warning
  def severity(_level), do: :notice

  defp rank(level),
    do:
      Enum.find_index(@levels_most_severe_first, &(&1 == level)) ||
        length(@levels_most_severe_first)

  # Alarms set before the dashboard subscribed have no known set time; they
  # sort as the oldest.
  defp set_at_key(%Alarm{set_at: nil}), do: 0
  defp set_at_key(%Alarm{set_at: set_at}), do: DateTime.to_unix(set_at, :microsecond)

  defp change(%{state: :set} = event),
    do: {:set, Alarm.new(event.id, event.description, event.level, wall_time(event.timestamp))}

  # Alarmist reports an alarm it forgets, such as a managed alarm that is
  # removed, as `:unknown`; it is no longer set.
  defp change(%{state: state, id: id}) when state in [:clear, :unknown], do: {:clear, id}

  # An alarm is among `get_alarm_ids(level: level)` for its own level and
  # every less severe one, so asking from the least severe up leaves each
  # alarm at its own.
  defp levels do
    for level <- Enum.sort(Logger.levels(), &(Logger.compare_levels(&1, &2) != :gt)),
        id <- alarmist().get_alarm_ids(level: level),
        into: %{},
        do: {id, level}
  end

  defp wall_time(monotonic) do
    (monotonic + System.time_offset(:native))
    |> System.convert_time_unit(:native, :microsecond)
    |> DateTime.from_unix!(:microsecond)
  end

  defp alarmist, do: Module.concat([:Alarmist])
  defp event_struct, do: Module.concat([:Alarmist, :Event])
end
