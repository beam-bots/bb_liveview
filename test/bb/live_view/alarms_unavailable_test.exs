# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.AlarmsUnavailableTest do
  # Alarmist can't be stopped cleanly once its handler is installed, so a
  # node without it is stood in for by stubbing `Alarms.subscribe/0`. The
  # stub is global, for the dashboard's process, so this can't be async.
  use BB.LiveView.FeatureCase, async: false
  use Mimic

  alias BB.LiveView.Alarms

  setup :set_mimic_global

  setup do
    stub(Alarms, :subscribe, fn -> :unavailable end)
    :ok
  end

  test "the dashboard has no Alarms screen and no alarm count", %{conn: conn} do
    conn
    |> visit("/robot")
    |> assert_has("[data-role=screen-tab][data-screen=operate]")
    |> refute_has("[data-role=screen-tab][data-screen=alarms]")
    |> refute_has("[data-role=alarm-status]")
  end

  test "the Alarms screen falls back to the first screen", %{conn: conn} do
    conn
    |> visit("/robot?screen=alarms")
    |> assert_has("[data-role=screen][data-screen=operate]")
  end
end
