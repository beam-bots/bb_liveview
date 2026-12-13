# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.CommandRobot.RunForever do
  @moduledoc false

  # A command that never completes on its own — it stays running until cancelled.
  #
  # Used to exercise the dashboard's handling of long-running/continuous commands.

  use BB.Command

  @impl BB.Command
  def handle_command(_goal, _context, state), do: {:noreply, state}

  @impl BB.Command
  def result(%{result: nil}), do: {:error, :cancelled}
  def result(%{result: result}), do: result
end

defmodule BB.LiveView.CommandRobot.Echo do
  @moduledoc false

  # A command that completes at once, returning its goal.

  use BB.Command

  @impl BB.Command
  def handle_command(goal, _context, state), do: {:stop, :normal, %{state | result: goal}}

  @impl BB.Command
  def result(%{result: goal}), do: {:ok, goal}
end

defmodule BB.LiveView.CommandRobot do
  @moduledoc false

  # A minimal robot for dashboard tests: two continuous commands sharing a
  # one-at-a-time category, a command that takes an argument, and one that
  # needs the robot armed.

  use BB

  settings do
    name(:command_robot)
  end

  commands do
    category :motion do
      concurrency_limit(1)
    end

    command :run_forever do
      handler(BB.LiveView.CommandRobot.RunForever)
      allowed_states([:disarmed])
      category(:motion)
    end

    command :wander do
      handler(BB.LiveView.CommandRobot.RunForever)
      allowed_states([:disarmed])
      category(:motion)
    end

    command :echo do
      handler(BB.LiveView.CommandRobot.Echo)
      allowed_states([:disarmed])

      argument :message, :string do
        required(true)
      end
    end

    command :home do
      handler(BB.LiveView.CommandRobot.Echo)
    end
  end

  topology do
    link :base_link do
    end
  end
end
