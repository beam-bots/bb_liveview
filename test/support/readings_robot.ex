# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.ReadingsRobot.QuietSensor do
  @moduledoc false

  # A sensor that never publishes, so a test publishes its messages for it. It
  # answers `:path` with the path `bb` gave it.

  use BB.Sensor

  @impl BB.Sensor
  def init(opts), do: {:ok, %{bb: Keyword.fetch!(opts, :bb)}}

  @impl BB.Sensor
  def handle_call(:path, _from, state), do: {:reply, state.bb.path, state}
end

defmodule BB.LiveView.ReadingsRobot do
  @moduledoc false

  # A robot with a sensor for each of `bb_liveview`'s message-type panels: one
  # on the robot itself, one on a link and the rest beneath a joint, so the
  # panels find each one's topic however it is attached.
  #
  # The bus panel's refresh rate is so low that only a test hands it its
  # messages, by sending the dashboard the flush it would have scheduled.

  use BB, extensions: [BB.LiveView.Dashboard]

  alias BB.LiveView.Panel
  alias BB.LiveView.ReadingsRobot.QuietSensor

  settings do
    name(:readings_robot)
  end

  sensors do
    sensor(:battery, QuietSensor)
  end

  topology do
    link :base_link do
      sensor(:imu, QuietSensor)

      joint :mast do
        type(:fixed)
        sensor(:bus, QuietSensor)

        link :mast_link do
          sensor(:sonar, QuietSensor)
        end
      end
    end
  end

  dashboard do
    screen :readings do
      layout(:grid)
      columns(4)

      panel({Panel.BatteryState, sensor: :battery}, title: "Battery")
      panel({Panel.PowerState, sensor: :bus, refresh_rate: ~u(0.001 hertz)}, title: "Bus")
      panel({Panel.Imu, sensor: :imu}, title: "IMU")
      panel({Panel.Range, sensor: :sonar}, title: "Sonar")
    end
  end
end
