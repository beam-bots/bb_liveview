# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Panel.Range do
  alias BB.LiveView.Panel

  @options_schema Panel.sensor_options() ++ [window: Panel.window_option()]

  @moduledoc """
  A sensor's `BB.Message.Sensor.Range`: the distance it reads, with a
  sparkline. A reading beyond the sensor's maximum range shows as clear,
  and one inside its minimum as too close; the sparkline draws them at the
  maximum and minimum.

      panel {BB.LiveView.Panel.Range, sensor: :front_sonar}, title: "Front"

  ## Options

  #{Spark.Options.docs(@options_schema)}
  """
  use BB.LiveView.Panel

  alias BB.Message.Sensor.Range

  @radiation %{infrared: "Infrared", ultrasound: "Ultrasound"}

  @impl Panel
  def options_schema, do: @options_schema

  @impl Phoenix.LiveComponent
  def render(assigns) do
    assigns = assign(assigns, :radiation, @radiation)

    ~H"""
    <div>
      <.panel title={@title} message={@message} class="bb-range">
        <:cell :let={%Range{} = range} label="Distance">
          <.value
            :if={reading(range) == :in_range}
            value={Localize.Unit.new!(range.range, "meter")}
            fractional_digits={2}
          />
          <span :if={reading(range) == :too_close} class="bb-value" data-role="too-close">
            <span class="bb-value-number">Too close</span>
          </span>
          <span :if={reading(range) == :clear} class="bb-value" data-role="out-of-range">
            <span class="bb-value-number">Clear</span>
          </span>
          <.sparkline
            id={"#{@id}-range"}
            value={sparkline_value(range)}
            sample={@message.monotonic_time}
            window={@window}
            min={range.min_range}
            max={range.max_range}
          />
          <span class="bb-reading-note">
            {@radiation[range.radiation_type]} · {format_metres(range.min_range)}–{format_metres(range.max_range)}
          </span>
        </:cell>
      </.panel>
    </div>
    """
  end

  defp reading(%Range{range: :infinity}), do: :clear
  defp reading(%Range{range: range, max_range: max}) when range > max, do: :clear
  defp reading(%Range{range: range, min_range: min}) when range < min, do: :too_close
  defp reading(%Range{}), do: :in_range

  defp sparkline_value(range) do
    case reading(range) do
      :clear -> range.max_range
      :too_close -> range.min_range
      :in_range -> range.range
    end
  end

  defp format_metres(metres) do
    {:ok, text} = Localize.Unit.to_string(Localize.Unit.new!(metres, "meter"), format: :short)
    text
  end
end
