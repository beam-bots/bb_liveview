# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Panel.BatteryState do
  alias BB.LiveView.Panel

  @options_schema Panel.sensor_options() ++ [window: Panel.window_option()]

  @moduledoc """
  A sensor's `BB.Message.Sensor.BatteryState`: its charge, when the sensor
  knows it, its voltage with a sparkline, its current, and whether it is
  charging and healthy.

      panel {BB.LiveView.Panel.BatteryState, sensor: :battery}, title: "Battery"

  ## Options

  #{Spark.Options.docs(@options_schema)}
  """
  use BB.LiveView.Panel

  alias BB.Message.Sensor.BatteryState

  @status %{
    charging: "Charging",
    discharging: "Discharging",
    full: "Full",
    not_charging: "Not charging",
    unknown: "Status unknown"
  }

  @health %{
    cold: {"Too cold", "warning"},
    dead: {"Dead", "danger"},
    good: {"Healthy", "success"},
    overheat: {"Overheating", "danger"},
    overvoltage: {"Overvoltage", "danger"},
    unknown: {"Health unknown", "muted"}
  }

  @impl Panel
  def options_schema, do: @options_schema

  @impl Phoenix.LiveComponent
  def render(assigns) do
    assigns = assign(assigns, status: @status, health: @health)

    ~H"""
    <div>
      <.panel title={@title} message={@message} class="bb-battery-state">
        <:cell :if={not present?(@message)} label="Battery">
          <span class="bb-reading-note" data-role="battery-absent">No battery</span>
        </:cell>
        <:cell :let={%BatteryState{} = battery} :if={charge_known?(@message)} label="Charge">
          <.value value={Localize.Unit.new!(battery.percentage * 100, "percent")} fractional_digits={0} />
        </:cell>
        <:cell :let={%BatteryState{} = battery} label="Voltage">
          <.value value={Localize.Unit.new!(battery.voltage, "volt")} fractional_digits={2} />
          <.sparkline id={"#{@id}-voltage"} value={battery.voltage} sample={@message.monotonic_time} window={@window} />
        </:cell>
        <:cell :let={%BatteryState{} = battery} label="Current">
          <.value value={Localize.Unit.new!(battery.current, "ampere")} fractional_digits={2} class="bb-value-small" />
          <span class="bb-reading-note">{@status[battery.power_supply_status]}</span>
          <.badge variant={elem(@health[battery.power_supply_health], 1)}>
            {elem(@health[battery.power_supply_health], 0)}
          </.badge>
        </:cell>
      </.panel>
    </div>
    """
  end

  defp charge_known?(%BB.Message{payload: %BatteryState{present: true, percentage: percentage}}),
    do: is_float(percentage)

  defp charge_known?(_message), do: false

  defp present?(%BB.Message{payload: %BatteryState{present: present}}), do: present
  defp present?(nil), do: true
end
