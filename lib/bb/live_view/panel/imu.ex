# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Panel.Imu do
  alias BB.LiveView.Panel

  @options_schema Panel.sensor_options()

  @moduledoc """
  A sensor's `BB.Message.Sensor.Imu`: its orientation as roll, pitch and
  yaw, its angular velocity and its linear acceleration.

  Roll, pitch and yaw are the orientation's `:xyz` Euler angles, which
  can't be told apart near ±90° of pitch.

      panel {BB.LiveView.Panel.Imu, sensor: :imu}, title: "IMU"

  ## Options

  #{Spark.Options.docs(@options_schema)}
  """
  use BB.LiveView.Panel

  alias BB.Math.{Quaternion, Vec3}
  alias BB.Message.Sensor.Imu

  @impl Panel
  def options_schema, do: @options_schema

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div>
      <.panel title={@title} message={@message} class="bb-imu">
        <:cell :let={%Imu{} = imu} label="Orientation">
          <.axes axes={orientation(imu.orientation)} />
        </:cell>
        <:cell :let={%Imu{} = imu} label="Angular velocity">
          <.axes axes={vector(imu.angular_velocity, "radian-per-second")} />
        </:cell>
        <:cell :let={%Imu{} = imu} label="Acceleration">
          <.axes axes={vector(imu.linear_acceleration, "meter-per-square-second")} />
        </:cell>
      </.panel>
    </div>
    """
  end

  attr(:axes, :list, required: true)

  defp axes(assigns) do
    ~H"""
    <dl class="bb-axes">
      <%= for {name, value} <- @axes do %>
        <dt>{name}</dt>
        <dd><.value value={value} fractional_digits={2} class="bb-value-small" /></dd>
      <% end %>
    </dl>
    """
  end

  defp orientation(quaternion) do
    {roll, pitch, yaw} = Quaternion.to_euler(quaternion, :xyz)

    [
      {"Roll", degrees(roll)},
      {"Pitch", degrees(pitch)},
      {"Yaw", degrees(yaw)}
    ]
  end

  defp degrees(radians), do: Localize.Unit.new!(radians * 180 / :math.pi(), "degree")

  defp vector(%Vec3{} = vector, unit) do
    [
      {"X", Localize.Unit.new!(Vec3.x(vector), unit)},
      {"Y", Localize.Unit.new!(Vec3.y(vector), unit)},
      {"Z", Localize.Unit.new!(Vec3.z(vector), unit)}
    ]
  end
end
