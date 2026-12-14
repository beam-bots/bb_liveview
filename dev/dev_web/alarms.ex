# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule DevWeb.Alarms do
  @moduledoc """
  Sets and clears made-up alarms, so the dev dashboard's alarm display has
  something to show: `/__dev/alarms/set` raises them all, `/__dev/alarms/clear`
  clears them, and `/__dev/alarms/toggle` flips one robot alarm, to watch it
  come and go.
  """
  @behaviour Plug

  import Plug.Conn

  @alarms [
    {{Dev.TestRobot.Alarms.ServoOverheat, :shoulder_pitch}, "Servo at 78 °C, limit 70 °C",
     :critical},
    {{Dev.TestRobot.Alarms.CameraStalled, :camera}, "No frames for 2.4 s", :warning},
    {Dev.TestRobot.Alarms.LowBattery, "11.1 V, 18% left", :notice},
    {{:disk_almost_full, ~c"/data"}, [], :warning}
  ]

  @toggled {Dev.TestRobot.Alarms.JointLimit, :wrist}

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(%{path_info: [action]} = conn, _opts) do
    apply_action(action)
    send_resp(conn, 200, "#{action}: #{inspect(Alarmist.get_alarm_ids())}\n")
  end

  defp apply_action("set") do
    for {id, description, level} <- @alarms do
      Alarmist.set_alarm_level(id, level)
      :alarm_handler.set_alarm({id, description})
    end
  end

  defp apply_action("clear") do
    for {id, _description, _level} <- @alarms, do: :alarm_handler.clear_alarm(id)
    :alarm_handler.clear_alarm(@toggled)
  end

  defp apply_action("toggle") do
    if Alarmist.alarm_state(@toggled) == :set do
      :alarm_handler.clear_alarm(@toggled)
    else
      Alarmist.set_alarm_level(@toggled, :error)
      :alarm_handler.set_alarm({@toggled, "Wrist at 98% of its range"})
    end
  end
end
