# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule Dev.Drive do
  @moduledoc """
  The dev dashboard's `:drive` functions. The arm has no wheels, so they only
  log what the Drive panel sends.
  """
  require Logger

  def stop(robot), do: Logger.debug("drive #{inspect(robot)} stop")

  def tick(robot, throttle, turn),
    do: Logger.debug("drive #{inspect(robot)} throttle=#{throttle} turn=#{turn}")
end
