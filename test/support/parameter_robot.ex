# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.ParameterRobot do
  @moduledoc false

  # A robot whose parameters cover each type the parameters widget can render,
  # including unit-typed parameters with and without bounds, in nested groups,
  # at the top level, and across a bridge.
  #
  # Tests seed the bridge's remote parameters with
  # `BB.Test.ParameterBridge.set_remote_params/2` once the robot is running:
  # the bridge has no options schema, so passing them as options fails `bb`'s
  # child-spec verifier.

  use BB

  settings do
    name(:parameter_robot)
  end

  parameters do
    group :motion do
      param(:gain, type: :float, default: 0.5, min: 0.0, max: 1.0)
      param(:taps, type: :integer, default: 4, min: 0, max: 127)

      param(:trim,
        type: {:unit, :degree},
        default: ~u(0 degree),
        min: ~u(-30 degree),
        max: ~u(30 degree)
      )

      param(:reach, type: {:unit, :meter}, default: ~u(0.5 meter))
      param(:profile, type: :atom, default: :linear)
      param(:label, type: :string, default: "waist")
      param(:inverted, type: :boolean, default: false)

      group :limits do
        param(:speed, type: :float, default: 1.0)
      end
    end

    group :servos do
      group :left_wheel do
        group :pid do
          param(:kp, type: :float, default: 2.0, min: 0.0, max: 10.0)
        end
      end
    end

    param(:volume, type: :integer, default: 3)

    bridge(:flight, BB.Test.ParameterBridge)
  end

  topology do
    link :base_link do
    end
  end
end
