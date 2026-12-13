# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule Dev.Tracker do
  @moduledoc false

  # Publishes a marker circling the frame beneath a camera's topic, so the dev
  # dashboard has an annotation layer to draw and toggle.

  use BB.Sensor
  import BB.Unit
  import BB.Unit.Option

  alias BB.LiveView.Sighting

  @centre {160, 120}
  @radius 80
  @step :math.pi() / 20

  @impl BB.Sensor
  def options_schema do
    Spark.Options.new!(
      camera: [
        type: {:list, :atom},
        doc: "The camera's path beneath `:sensor`, e.g. `[:base_link, :head_camera]`",
        required: true
      ],
      publish_rate: [
        type: unit_type(compatible: :hertz),
        doc: "How often the marker moves",
        default: ~u(10 hertz)
      ]
    )
  end

  @impl BB.Sensor
  def init(opts) do
    bb = Keyword.fetch!(opts, :bb)
    topic = [:sensor | Keyword.fetch!(opts, :camera)] ++ [List.last(bb.path)]
    loop = BB.Loop.new(bb, clock: {:rate, Keyword.get(opts, :publish_rate, ~u(10 hertz))})

    {:ok, %{bb: bb, topic: topic, angle: 0.0, loop: BB.Loop.arm(loop)}}
  end

  @impl BB.Sensor
  def handle_info(:tick, state) do
    {_dt, _skipped, loop} = BB.Loop.tick(state.loop)
    {centre_x, centre_y} = @centre
    at = {centre_x + @radius * :math.cos(state.angle), centre_y + @radius * :math.sin(state.angle)}

    BB.publish(state.bb.robot, state.topic, BB.Message.new!(Sighting, :tracker, at: at))

    {:noreply, %{state | angle: state.angle + @step, loop: loop}}
  end

  @impl BB.Sensor
  def terminate(_reason, state) do
    BB.Loop.cancel(state.loop)
    :ok
  end
end
