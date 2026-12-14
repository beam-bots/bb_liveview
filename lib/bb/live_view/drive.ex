# SPDX-FileCopyrightText: 2026 Lars Wikman
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Drive do
  @schema [
    publish: [
      type: {:tuple, [:atom, :atom]},
      required: true,
      doc: "`{module, function}` called as `function(robot, throttle, turn)` on every tick."
    ],
    stop: [
      type: {:tuple, [:atom, :atom]},
      required: true,
      doc: "`{module, function}` called as `function(robot)` when driving stops."
    ],
    rate: [
      type: :pos_integer,
      default: 20,
      doc: "Ticks per second while a drive key is held."
    ],
    throttle_scale: [
      type: {:or, [:float, :integer]},
      default: 1.0,
      doc: "Multiplies the throttle."
    ],
    turn_scale: [
      type: {:or, [:float, :integer]},
      default: 1.0,
      doc: "Multiplies the turn."
    ]
  ]

  @moduledoc """
  Hold-to-drive for the dashboard: the `drive` panel of
  `BB.LiveView.Dashboard`.

      dashboard do
        screen :operate do
          main do
            visualisation()
            camera()
          end

          side do
            drive publish: {MyRobot.Drive, :tick}, stop: {MyRobot.Drive, :stop}
            commands()
            joints()
          end
        end

        screen :tune do
          main do
            parameters()
          end
        end
      end

  A `dashboard` section replaces the default screens, so put the `drive` line
  in a screen you already declare rather than in one on its own.

  Once its user takes control, the
  arrow keys (or WASD) and an on-screen pad set a throttle (up/down) and a turn
  (left/right) of -1, 0 or 1, scaled by `:throttle_scale` and `:turn_scale`.
  While one is held, the browser asks for a tick `:rate` times a second and
  `publish` is called as `publish(robot, throttle, turn)`; when they are all
  let go, `stop(robot)` is called. Turn is positive to the left.

  This is the same contract as bb_tui's drive extension, so one pair of
  functions serves both.

  ## Making `publish` safe

  Ticks come from the browser, so they stop arriving if it hangs, loses its
  connection or is closed, and `stop` may then never be called. `publish`
  should leave the robot moving only for a short while (a few ticks' worth),
  so that it stops by itself when the ticks do. For example, by sending a
  velocity command with a duration:

      def tick(robot, throttle, _turn) do
        BB.Actuator.set_velocity(robot, :drive_motor, throttle * @max_speed, duration: 250)
      end

  The panel calls `publish` whether or not the robot is armed; it only tells
  the user to arm it, unlike the joint sliders, which are disabled while the
  robot is disarmed. Send actuator commands with the `BB.Actuator`
  functions, as above, and a disarmed robot refuses them. A `publish` that
  moves the robot some other way must check `BB.Safety.armed?/1` itself.

  ## Options

  #{Spark.Options.docs(@schema)}
  """

  require Logger

  alias BB.LiveView.Dashboard.Panel

  @doc false
  @spec schema() :: keyword()
  def schema, do: @schema

  @doc false
  @spec available?(Panel.t()) :: boolean()
  def available?(%Panel{type: :drive, publish: {pmod, pfun}, stop: {smod, sfun}}) do
    exported?(pmod, pfun, 3) and exported?(smod, sfun, 1)
  end

  # Clamps the throttle and turn to -1.0..1.0 before scaling them, so a
  # browser can't ask for more than the panel's scales allow.
  @doc false
  @spec tick(Panel.t(), module(), number(), number()) :: {float(), float()}
  def tick(%Panel{type: :drive} = drive, robot, throttle, turn) do
    throttle = clamp(throttle) * drive.throttle_scale
    turn = clamp(turn) * drive.turn_scale
    call(drive.publish, [robot, throttle, turn])
    {throttle, turn}
  end

  @doc false
  @spec stop(Panel.t(), module()) :: :ok
  def stop(%Panel{type: :drive} = drive, robot) do
    call(drive.stop, [robot])
    :ok
  end

  defp clamp(value) when is_number(value), do: value |> max(-1.0) |> min(1.0) |> Kernel.*(1.0)

  defp exported?(module, function, arity),
    do: Code.ensure_loaded?(module) and function_exported?(module, function, arity)

  # A failing drive function is the host's bug, not a reason to take the
  # dashboard down with it.
  defp call({module, function}, args) do
    apply(module, function, args)
  rescue
    error ->
      Logger.warning(
        "#{inspect(module)}.#{function}/#{length(args)} raised: #{Exception.message(error)}"
      )
  catch
    kind, reason ->
      Logger.warning(
        "#{inspect(module)}.#{function}/#{length(args)} failed: #{kind} #{inspect(reason)}"
      )
  end
end
