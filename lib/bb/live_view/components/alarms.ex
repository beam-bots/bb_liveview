# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.Alarms do
  @moduledoc """
  The node's active alarms, on the dashboard's Alarms screen: the robot's
  own first, then the rest of the node's, each most severe first.

  `DashboardLive` keeps the alarms (see `BB.LiveView.Alarms`) and passes the
  list in as `alarms`. `status/1` is the count in the status strip.
  """
  use Phoenix.LiveComponent

  import BB.LiveView.Components

  alias BB.LiveView.Alarms
  alias BB.LiveView.Alarms.Alarm

  @impl Phoenix.LiveComponent
  def update(assigns, socket) do
    socket = assign(socket, assigns)
    robot = socket.assigns.robot_module

    {own, others} =
      socket.assigns.alarms
      |> Alarms.sort(robot)
      |> Enum.split_with(&Alarm.belongs_to?(&1, robot))

    {:ok, assign(socket, own: own, others: others)}
  end

  @doc "How many alarms are set, coloured by the most severe; a link to the Alarms screen."
  attr(:alarms, :list, required: true)

  def status(assigns) do
    assigns = assign(assigns, :worst, Alarms.worst_level(assigns.alarms))

    ~H"""
    <.link
      patch="?screen=alarms"
      class={["bb-alarm-status", @worst && "bb-alarm-status-#{Alarms.severity(@worst)}"]}
      data-role="alarm-status"
    >
      <span :if={@worst} class="bb-alarm-glyph" aria-hidden="true">{glyph(@worst)}</span>
      {count(@alarms)}
    </.link>
    """
  end

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div>
      <.panel title={@title} class="bb-alarms">
        <p :if={@own == [] and @others == []} class="bb-empty-state-message" data-role="no-alarms">
          No alarms
        </p>

        <.alarm_group :if={@own != []} id={"#{@id}-own"} label="This robot" alarms={@own} />
        <.alarm_group
          :if={@others != []}
          id={"#{@id}-others"}
          label={if @own == [], do: "On this node", else: "Elsewhere on this node"}
          alarms={@others}
        />
      </.panel>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:alarms, :list, required: true)

  defp alarm_group(assigns) do
    ~H"""
    <section class="bb-alarm-group" data-role="alarm-group">
      <h3 class="bb-panel-cell-label">{@label}</h3>
      <ul class="bb-alarm-list">
        <li
          :for={alarm <- @alarms}
          class={["bb-alarm", "bb-alarm-#{Alarms.severity(alarm.level)}"]}
          data-role="alarm"
          data-level={alarm.level}
          title={inspect(alarm.id)}
        >
          <span class="bb-alarm-level">
            <span class="bb-alarm-glyph" aria-hidden="true">{glyph(alarm.level)}</span>
            {alarm.level}
          </span>
          <span class="bb-alarm-name" data-role="alarm-name">
            {alarm.name}<span :if={alarm.argument} class="bb-alarm-argument"> {"{#{alarm.argument}}"}</span>
          </span>
          <span :if={alarm.description} class="bb-alarm-description" data-role="alarm-description">
            {alarm.description}
          </span>
          <span class="bb-alarm-since">
            <span
              :if={alarm.set_at}
              id={"#{@id}-#{:erlang.phash2(alarm.id)}-since"}
              phx-hook="Elapsed"
              phx-update="ignore"
              data-since={DateTime.to_iso8601(alarm.set_at)}
            >
              {Calendar.strftime(alarm.set_at, "%H:%M:%S")}
            </span>
          </span>
        </li>
      </ul>
    </section>
    """
  end

  defp count([]), do: "No alarms"
  defp count([_alarm]), do: "1 alarm"
  defp count(alarms), do: "#{length(alarms)} alarms"

  defp glyph(level) do
    case Alarms.severity(level) do
      :critical -> "◆"
      :warning -> "▲"
      :notice -> "●"
    end
  end
end
