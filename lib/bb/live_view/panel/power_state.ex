# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Panel.PowerState do
  alias BB.LiveView.Panel

  @options_schema Panel.sensor_options() ++ [window: Panel.window_option()]

  @moduledoc """
  A sensor's `BB.Message.Sensor.PowerState`: its voltage and current, each
  with a sparkline, and its power when the sensor measures it.

      panel {BB.LiveView.Panel.PowerState, sensor: :battery_bus}, title: "Battery"

  ## Options

  #{Spark.Options.docs(@options_schema)}
  """
  use BB.LiveView.Panel

  alias BB.Message.Sensor.PowerState

  @impl Panel
  def options_schema, do: @options_schema

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div>
      <.panel title={@title} message={@message} class="bb-power-state">
        <:cell :let={%PowerState{} = power} label="Voltage">
          <.value value={Localize.Unit.new!(power.voltage, "volt")} fractional_digits={2} />
          <.sparkline id={"#{@id}-voltage"} value={power.voltage} sample={@message.monotonic_time} window={@window} />
        </:cell>
        <:cell :let={%PowerState{} = power} label="Current">
          <.value value={Localize.Unit.new!(power.current, "ampere")} fractional_digits={2} />
          <.sparkline id={"#{@id}-current"} value={power.current} sample={@message.monotonic_time} window={@window} />
        </:cell>
        <:cell :let={%PowerState{} = power} label="Power">
          <.value value={power.power && Localize.Unit.new!(power.power, "watt")} />
          <span :if={is_nil(power.power)} class="bb-reading-note">Not measured</span>
        </:cell>
      </.panel>
    </div>
    """
  end
end
