# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.DashboardRobot.Note do
  @moduledoc false

  # A custom panel that shows the text it is given.

  use BB.LiveView.Panel

  @impl BB.LiveView.Panel
  def options_schema, do: [text: [type: :string, required: true]]

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div>
      <.panel title={@title}>
        <p data-role="note">{@text}</p>
      </.panel>
    </div>
    """
  end
end

defmodule BB.LiveView.DashboardRobot do
  @moduledoc false

  # A robot that declares its own dashboard screens: a split screen with tabs
  # in `main`, and a grid screen with a custom panel and one naming a module
  # that doesn't exist.
  #
  # Its topology supervisor gives up on the first crash, so a test can put it
  # in `:error` by killing one of the supervisor's children.

  use BB, extensions: [BB.LiveView.Dashboard]

  settings do
    name(:dashboard_robot)
    topology_max_restarts(0)
  end

  commands do
    command :run_forever do
      handler(BB.LiveView.CommandRobot.RunForever)
      allowed_states([:disarmed])
    end

    command :sleep do
      handler(BB.LiveView.CommandRobot.RunForever)
      allowed_states([:disarmed])
    end
  end

  parameters do
    group :motion do
      param(:gain, type: :float, default: 0.5, min: 0.0, max: 1.0)

      group :limits do
        param(:speed, type: :float, default: 1.0)
      end
    end

    group :lights do
      param(:on, type: :boolean, default: false)
    end
  end

  topology do
    link :base_link do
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
    screen :operate do
      main do
        visualisation()
        event_stream(title: "Recent", filter: [:command])
      end

      side do
        commands([:run_forever])
        joints([:waist])
      end
    end

    screen :monitor do
      title("Wall")
      layout(:grid)
      columns(3)

      panel({BB.LiveView.DashboardRobot.Note, text: "hello"}, span: {2, 1})
      panel(BB.LiveView.DashboardRobot.Missing)
      parameters([[:motion, :limits]])
    end
  end
end
