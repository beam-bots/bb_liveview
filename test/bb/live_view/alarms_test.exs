# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

# Defined ahead of the test module: ExUnit can start an async module's
# tests before the rest of its file has compiled.
defmodule BB.LiveView.AlarmsTest.Managed do
  @moduledoc false
  use Alarmist.Alarm

  alarm_if do
    BB.LiveView.AlarmsTest.ManagedSource
  end
end

defmodule BB.LiveView.AlarmsTest do
  use ExUnit.Case, async: true

  alias BB.LiveView.Alarms
  alias BB.LiveView.Alarms.Alarm

  describe "Alarm.new/4" do
    test "names a module alarm by its last segment, and its arguments after" do
      alarm = Alarm.new({MyRobot.Alarms.CameraStalled, :rear_left, 2}, "no frames", :error, nil)

      assert %Alarm{type: MyRobot.Alarms.CameraStalled, name: "CameraStalled"} = alarm
      assert alarm.argument == "rear_left, 2"
      assert alarm.description == "no frames"
    end

    test "names an Erlang alarm by its atom" do
      assert %Alarm{name: "disk_almost_full", argument: "/data"} =
               Alarm.new({:disk_almost_full, ~c"/data"}, [], :warning, nil)
    end

    test "says nothing for an empty description, and inspects one that isn't text" do
      assert %Alarm{description: nil} = Alarm.new(:a, [], :warning, nil)
      assert %Alarm{description: nil} = Alarm.new(:a, "", :warning, nil)
      assert %Alarm{description: "%{temp: 92}"} = Alarm.new(:a, %{temp: 92}, :warning, nil)
    end

    test "names a tuple id that doesn't start with an atom by the whole id" do
      for id <- [{"string", :x}, {{:a, :b}, :c}, {}] do
        alarm = Alarm.new(id, "odd", :warning, nil)

        assert %Alarm{type: nil, argument: nil} = alarm
        assert alarm.name == inspect(id)
        refute Alarm.belongs_to?(alarm, MyRobot)
      end
    end

    test "belongs to a robot when its type is beneath the robot's module" do
      assert Alarm.belongs_to?(Alarm.new(MyRobot.Alarms.Hot, nil, :warning, nil), MyRobot)
      refute Alarm.belongs_to?(Alarm.new(MyRobotTwo.Alarms.Hot, nil, :warning, nil), MyRobot)
      refute Alarm.belongs_to?(Alarm.new(:disk_almost_full, nil, :warning, nil), MyRobot)
    end
  end

  describe "apply_event/2" do
    test "sets, replaces and clears" do
      first = Alarm.new(:a, "first", :warning, ~U[2026-12-13 01:00:00Z])
      again = Alarm.new(:a, "again", :error, ~U[2026-12-13 02:00:00Z])

      alarms = Alarms.apply_event([], {:set, first})
      assert [%Alarm{description: "first"}] = alarms

      alarms = Alarms.apply_event(alarms, {:set, again})

      assert [%Alarm{description: "again", level: :error, set_at: ~U[2026-12-13 01:00:00Z]}] =
               alarms

      assert [] = Alarms.apply_event(alarms, {:clear, :a})
    end

    test "an alarm set before subscribing keeps an unknown set time when set again" do
      before = Alarm.new(:a, "first", :warning, nil)
      again = Alarm.new(:a, "again", :warning, ~U[2026-12-13 02:00:00Z])

      assert [%Alarm{description: "again", set_at: nil}] =
               Alarms.apply_event([before], {:set, again})
    end
  end

  describe "sort/2 and worst_level/1" do
    test "the robot's alarms first, then the most severe, then the longest set" do
      alarms = [
        Alarm.new(:node_warning, nil, :warning, nil),
        Alarm.new(MyRobot.Alarms.New, nil, :warning, ~U[2026-12-13 02:00:00Z]),
        Alarm.new(:node_critical, nil, :critical, nil),
        Alarm.new(MyRobot.Alarms.Old, nil, :warning, ~U[2026-12-13 01:00:00Z]),
        Alarm.new(MyRobot.Alarms.Bad, nil, :error, ~U[2026-12-13 03:00:00Z])
      ]

      assert ["Bad", "Old", "New", "node_critical", "node_warning"] =
               alarms |> Alarms.sort(MyRobot) |> Enum.map(& &1.name)

      assert Alarms.worst_level(alarms) == :critical
      assert Alarms.worst_level([]) == nil
    end
  end

  describe "subscribe/0 and event/1" do
    setup do
      id = :"alarmist_test_#{System.unique_integer([:positive])}"
      on_exit(fn -> :alarm_handler.clear_alarm(id) end)
      {:ok, id: id}
    end

    test "are available while Alarmist runs" do
      assert Alarms.available?()
      assert {:ok, alarms} = Alarms.subscribe()
      assert is_list(alarms)
    end

    test "the snapshot has each alarm's level, but not when it was set", %{id: id} do
      Alarmist.set_alarm_level(id, :critical)
      Alarmist.subscribe(id)
      :alarm_handler.set_alarm({id, "hot"})
      assert_receive %Alarmist.Event{id: ^id, state: :set}

      {:ok, alarms} = Alarms.subscribe()

      assert %Alarm{level: :critical, description: "hot", set_at: nil} =
               Enum.find(alarms, &(&1.id == id))
    end

    test "changes arrive with their level and time", %{id: id} do
      {:ok, _alarms} = Alarms.subscribe()

      :alarm_handler.set_alarm({id, "hot"})
      assert_receive %Alarmist.Event{id: ^id, state: :set} = set

      assert {:set, %Alarm{id: ^id, level: :warning, set_at: %DateTime{} = set_at}} =
               Alarms.event(set)

      assert DateTime.diff(DateTime.utc_now(), set_at, :second) in 0..5

      :alarm_handler.clear_alarm(id)
      assert_receive %Alarmist.Event{id: ^id, state: :clear} = clear
      assert {:clear, ^id} = Alarms.event(clear)
    end

    test "a managed alarm Alarmist forgets while it is set is cleared" do
      managed = BB.LiveView.AlarmsTest.Managed
      source = BB.LiveView.AlarmsTest.ManagedSource
      on_exit(fn -> :alarm_handler.clear_alarm(source) end)

      Alarmist.subscribe(managed)
      Alarmist.add_managed_alarm(managed)
      :alarm_handler.set_alarm({source, nil})
      assert_receive %Alarmist.Event{id: ^managed, state: :set}

      Alarmist.remove_managed_alarm(managed)
      assert_receive %Alarmist.Event{id: ^managed, state: :unknown} = forgotten
      assert Alarms.event(forgotten) == {:clear, managed}
    end

    test "other messages aren't alarm changes" do
      assert Alarms.event({:bb, [:sensor], :whatever}) == nil
    end
  end
end
