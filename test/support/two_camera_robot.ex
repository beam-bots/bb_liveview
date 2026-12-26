# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.TwoCameraRobot do
  @moduledoc false

  # A real robot whose dashboard shows two cameras side by side, each in its
  # own panel, for checking that annotations reach both. Its cameras come from
  # `BB.LiveView.SyntheticCamera`; the sensors are only here so the dashboard
  # can name them.

  use BB, extensions: [BB.LiveView.Dashboard]

  settings do
    name(:bb_liveview_two_camera_robot)
  end

  topology do
    link :base_link do
      sensor(:eye, {BB.Sensor.Mimic, source: :waist})
      sensor(:tail, {BB.Sensor.Mimic, source: :waist})

      joint :waist do
        type(:revolute)

        limit do
          lower(~u(-90 degree))
          upper(~u(90 degree))
          effort(~u(1 newton_meter))
          velocity(~u(1 degree_per_second))
        end

        link :arm_link do
        end
      end
    end
  end

  dashboard do
    screen :watch do
      layout(:grid)
      columns(2)

      camera(:eye)
      camera(:tail)
    end
  end
end
