# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule Dev.Readings do
  @moduledoc false

  # Publishes made-up readings of one kind on its own topic, so the dev
  # dashboard's message-type panels have something to show: a draining
  # battery, a power bus that sags under load, an IMU rocking about its axes,
  # or a range sensor with something drifting in and out of range.

  use BB.Sensor
  import BB.Unit
  import BB.Unit.Option

  alias BB.Math.{Quaternion, Vec3}
  alias BB.Message.Sensor.{BatteryState, Imu, PowerState, Range}

  @impl BB.Sensor
  def options_schema do
    Spark.Options.new!(
      kind: [
        type: {:in, [:battery, :imu, :power, :range]},
        doc: "Which readings to publish",
        required: true
      ],
      publish_rate: [
        type: unit_type(compatible: :hertz),
        doc: "How often to publish",
        default: ~u(10 hertz)
      ]
    )
  end

  @impl BB.Sensor
  def init(opts) do
    bb = Keyword.fetch!(opts, :bb)
    loop = BB.Loop.new(bb, clock: {:rate, Keyword.get(opts, :publish_rate, ~u(10 hertz))})

    {:ok, %{bb: bb, kind: Keyword.fetch!(opts, :kind), t: 0.0, loop: BB.Loop.arm(loop)}}
  end

  @impl BB.Sensor
  def handle_info(:tick, state) do
    {dt, _skipped, loop} = BB.Loop.tick(state.loop)
    t = state.t + (dt || 0.0)
    name = List.last(state.bb.path)
    {payload, attrs} = reading(state.kind, t)

    BB.publish(state.bb.robot, [:sensor | state.bb.path], BB.Message.new!(payload, name, attrs))

    {:noreply, %{state | t: t, loop: loop}}
  end

  @impl BB.Sensor
  def terminate(_reason, state) do
    BB.Loop.cancel(state.loop)
    :ok
  end

  defp reading(:battery, t) do
    charge = 0.9 - rem(trunc(t), 600) / 600 * 0.6

    {BatteryState,
     voltage: 21.0 + charge * 4.2 + 0.05 * :math.sin(t * 1.3),
     current: -1.2 - 0.4 * :math.sin(t * 0.7),
     percentage: charge,
     power_supply_status: :discharging,
     power_supply_health: :good}
  end

  defp reading(:power, t) do
    current = 0.8 + 0.6 * max(:math.sin(t * 0.5), 0.0) + 0.05 * :math.sin(t * 7.0)
    voltage = 12.4 - current * 0.3

    {PowerState, voltage: voltage, current: current, power: voltage * current}
  end

  defp reading(:imu, t) do
    roll = 0.2 * :math.sin(t * 1.1)
    pitch = 0.4 * :math.sin(t * 1.7)

    orientation =
      Quaternion.multiply(
        Quaternion.from_axis_angle(Vec3.unit_x(), roll),
        Quaternion.from_axis_angle(Vec3.unit_y(), pitch)
      )

    {Imu,
     orientation: orientation,
     angular_velocity: Vec3.new(0.22 * :math.cos(t * 1.1), 0.68 * :math.cos(t * 1.7), 0.0),
     linear_acceleration: Vec3.new(0.02, 9.81 * :math.sin(pitch), 9.81 * :math.cos(pitch))}
  end

  defp reading(:range, t) do
    distance = 2.4 + 2.2 * :math.sin(t * 0.3)

    {Range,
     radiation_type: :ultrasound,
     field_of_view: 0.5,
     min_range: 0.02,
     max_range: 4.0,
     range: if(distance > 4.0, do: :infinity, else: distance)}
  end
end
