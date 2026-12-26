# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.ParametersTest do
  use BB.LiveView.FeatureCase

  import Phoenix.ConnTest, only: [get: 2]
  import Phoenix.LiveViewTest

  alias BB.LiveView.Components.Parameters
  alias BB.LiveView.DashboardRobot
  alias BB.LiveView.ParameterRobot
  alias BB.Parameter
  alias BB.Test.ParameterBridge

  @tune "/parameter_robot?screen=tune"

  describe "parameters component" do
    test "renders parameters container", %{conn: conn} do
      start_parameter_robot!()

      conn
      |> visit(@tune)
      |> assert_has("[data-panel=tune-parameters] .bb-parameters")
      |> assert_has("[data-panel=tune-parameters] .bb-panel-title", text: "Parameters")
    end

    test "shows no parameters message when robot has no parameters" do
      html = render_parameters(BB.LiveView.TestRobot)

      assert html =~ "No parameters defined"
    end
  end

  describe "the group tree" do
    setup %{conn: conn} do
      start_parameter_robot!()
      {:ok, view, _html} = live(conn, @tune)
      %{view: view}
    end

    test "nests groups by path, with their parameter counts", %{view: view} do
      assert has_element?(view, group("local:motion"), "motion")
      assert has_element?(view, group("local:motion") <> " .bb-param-group-count", "8")
      assert has_element?(view, group("local:motion.limits"), "limits")
      assert has_element?(view, group("local:servos.left_wheel.pid"), "pid")
      assert has_element?(view, group("local:servos") <> " .bb-param-group-count", "1")
      assert has_element?(view, group("local:"), "general")

      assert has_element?(
               view,
               ~s([data-role=param-group][data-group="local:servos.left_wheel.pid"][style*="--bb-param-depth: 2"])
             )
    end

    test "counts every parameter on the panel", %{view: view} do
      assert has_element?(view, "[data-role=param-total]", "11 params")
    end

    test "shows a bridge as a remote group", %{view: view} do
      assert has_element?(view, group("bridge:flight") <> " [data-role=param-remote]", "remote")
    end

    test "opens on the first group", %{view: view} do
      assert has_element?(view, "[data-role=param-editor-title]", "motion")
      assert has_element?(view, group("local:motion") <> " [aria-current=true]")
    end

    test "collapses a parent group", %{view: view} do
      view
      |> element(group("local:servos") <> " [data-role=param-group-toggle]")
      |> render_click()

      assert has_element?(view, group("local:servos") <> " [aria-expanded=false]")
      refute has_element?(view, group("local:servos.left_wheel"))
      refute has_element?(view, group("local:servos.left_wheel.pid"))

      view
      |> element(group("local:servos") <> " [data-role=param-group-toggle]")
      |> render_click()

      assert has_element?(view, group("local:servos.left_wheel.pid"))
    end

    test "selecting a nested group shows its parameters", %{view: view} do
      select_group(view, "local:servos.left_wheel.pid")

      assert has_element?(view, "[data-role=param-editor-title]", "servos › left_wheel › pid")
      assert has_element?(view, ~s([id="param-range-servos.left_wheel.pid.kp"]))
      refute has_element?(view, ~s([id="param-range-motion.gain"]))
    end

    test "a parent group with no parameters of its own toggles rather than opens",
         %{view: view} do
      view |> element(group("local:servos") <> " .bb-param-group-button") |> render_click()

      refute has_element?(view, group("local:servos.left_wheel"))
      assert has_element?(view, "[data-role=param-editor-title]", "motion")
    end

    test "top-level parameters are in the general group", %{view: view} do
      select_group(view, "local:")

      assert has_element?(view, "[data-role=param-editor-title]", "general")
      assert has_element?(view, ~s([id="param-number-volume"]))
    end
  end

  describe "searching" do
    setup %{conn: conn} do
      start_parameter_robot!()
      {:ok, view, _html} = live(conn, @tune)
      %{view: view}
    end

    test "filters groups and parameters by path", %{view: view} do
      search(view, "SPEED")

      assert has_element?(view, "[data-role=param-editor-title]", "1 match for “SPEED”")
      assert has_element?(view, "[data-role=param-row][data-param='motion.limits.speed']")
      assert has_element?(view, group("local:motion.limits"), "motion › limits")
      refute has_element?(view, group("local:motion"))
      refute has_element?(view, group("local:servos"))
    end

    test "matches a group's name", %{view: view} do
      search(view, "left_wheel")

      assert has_element?(view, "[data-role=param-row][data-param='servos.left_wheel.pid.kp']")

      assert has_element?(
               view,
               "[data-role=param-row] .bb-param-hint",
               "servos › left_wheel › pid"
             )
    end

    test "matches remote parameters by bridge and id", %{view: view} do
      search(view, "flight.pitch")

      assert has_element?(view, "[data-role=param-row][data-param=PITCH_RATE_P]")
    end

    test "says when nothing matches", %{view: view} do
      search(view, "nothing_called_this")

      assert has_element?(view, "[data-role=param-groups]", "No groups or parameters match.")
    end

    test "choosing a group clears the search", %{view: view} do
      search(view, "speed")
      select_group(view, "local:motion.limits")

      assert has_element?(view, "[data-role=param-editor-title]", "motion › limits")
      assert has_element?(view, group("local:servos"))
    end
  end

  describe "the editor" do
    setup %{conn: conn} do
      start_parameter_robot!()
      {:ok, view, _html} = live(conn, @tune)
      %{view: view}
    end

    test "hints at each parameter's type and range", %{view: view} do
      assert has_element?(view, row("motion.gain") <> " .bb-param-hint", "float · 0.0–1.0")
      assert has_element?(view, row("motion.trim") <> " .bb-param-hint", "degree · -30–30")
    end

    test "gives the default once a parameter is changed", %{view: view} do
      :ok = Parameter.set(ParameterRobot, [:motion, :gain], 0.8)
      settled_render(view)

      assert has_element?(
               view,
               row("motion.gain") <> " .bb-param-hint",
               "float · 0.0–1.0 · default 0.5"
             )

      assert has_element?(view, row("motion.gain") <> " .bb-param-edited", "edited")
    end
  end

  describe "unit-typed parameters" do
    setup do
      start_parameter_robot!()
      :ok
    end

    test "renders a bounded parameter as a slider over its magnitudes", %{conn: conn} do
      conn
      |> visit(@tune)
      |> assert_has(
        ~s([id="slider-motion.trim"] input[type="range"][min="-30"][max="30"][step="0.6"][value="0"])
      )
      |> assert_has(~s([id="slider-motion.trim"] .bb-unit-label), text: "degree")
    end

    test "renders an unbounded parameter as its magnitude", %{conn: conn} do
      conn
      |> visit(@tune)
      |> assert_has(~s(.bb-number-input input[value="0.5"]))
      |> assert_has(".bb-number-input .bb-unit-label", text: "meter")
    end

    test "shows a value stored in a compatible unit in the declared unit", %{conn: conn} do
      radians = Localize.Unit.new!(0.26, "radian")
      :ok = Parameter.set(ParameterRobot, [:motion, :trim], radians)

      degrees = Localize.Unit.convert!(radians, "degree")

      conn
      |> visit(@tune)
      |> assert_has(~s([id="slider-motion.trim"] input[value="#{degrees.value}"]))
      |> assert_has(~s([id="slider-motion.trim"] .bb-unit-label), text: "degree")
    end
  end

  # Every write goes through the rendered form rather than a hand-built payload,
  # because the parameter each input writes to is carried by the markup: a test
  # that supplies the path itself passes against inputs a browser can't use.
  describe "editing a parameter" do
    setup %{conn: conn} do
      start_parameter_robot!()
      {:ok, view, _html} = live(conn, @tune)
      %{view: view}
    end

    test "the slider writes the magnitude in the declared unit", %{view: view} do
      view
      |> form(~s([id="param-range-motion.trim"]), %{"value" => "20"})
      |> render_change()

      assert {:ok, %Localize.Unit{value: 20.0, name: "degree"}} =
               Parameter.get(ParameterRobot, [:motion, :trim])
    end

    test "the slider's number input writes the magnitude in the declared unit", %{view: view} do
      view
      |> form(~s([id="param-number-motion.trim"]), %{"value" => "15"})
      |> render_change()

      assert {:ok, %Localize.Unit{value: 15.0, name: "degree"}} =
               Parameter.get(ParameterRobot, [:motion, :trim])
    end

    test "an unbounded parameter's number input writes the magnitude", %{view: view} do
      view
      |> form(~s([id="param-number-motion.reach"]), %{"value" => "1.25"})
      |> render_change()

      assert {:ok, %Localize.Unit{value: 1.25, name: "meter"}} =
               Parameter.get(ParameterRobot, [:motion, :reach])
    end

    test "an integer slider writes an integer", %{view: view} do
      view
      |> form(~s([id="param-range-motion.taps"]), %{"value" => "12"})
      |> render_change()

      assert {:ok, 12} = Parameter.get(ParameterRobot, [:motion, :taps])
    end

    test "an atom input writes the atom", %{view: view} do
      view
      |> form(~s([id="param-atom-motion.profile"]), %{"value" => ":cubic"})
      |> render_change()

      assert {:ok, :cubic} = Parameter.get(ParameterRobot, [:motion, :profile])
    end

    test "an atom the runtime has never seen is refused, not crashed on", %{view: view} do
      html =
        view
        |> form(~s([id="param-atom-motion.profile"]), %{"value" => "not_a_known_profile"})
        |> render_change()

      assert html =~ "bb-error-message"
      assert {:ok, :linear} = Parameter.get(ParameterRobot, [:motion, :profile])
    end

    test "a text input writes the string", %{view: view} do
      view
      |> form(~s([id="param-text-motion.label"]), %{"value" => "shoulder"})
      |> render_change()

      assert {:ok, "shoulder"} = Parameter.get(ParameterRobot, [:motion, :label])
    end

    test "the toggle flips a boolean", %{view: view} do
      view
      |> element(~s(input[type="checkbox"][phx-value-path="motion.inverted"]))
      |> render_click()

      assert {:ok, true} = Parameter.get(ParameterRobot, [:motion, :inverted])
    end
  end

  # The widget re-renders from the change notification the runtime publishes,
  # not from what was typed, so these render once that round trip is done.
  describe "showing a change" do
    setup %{conn: conn} do
      start_parameter_robot!()
      {:ok, view, _html} = live(conn, @tune)
      %{view: view}
    end

    test "moving a slider updates the number input beside it", %{view: view} do
      view
      |> form(~s([id="param-range-motion.gain"]), %{"value" => "0.8"})
      |> render_change()

      settled_render(view)
      assert has_element?(view, ~s([id="param-number-motion.gain"] input[value="0.8"]))
    end

    test "a change made elsewhere updates the inputs", %{view: view} do
      :ok = Parameter.set(ParameterRobot, [:motion, :taps], 12)

      settled_render(view)
      assert has_element?(view, ~s([id="param-range-motion.taps"] input[value="12"]))
      assert has_element?(view, ~s([id="param-number-motion.taps"] input[value="12"]))
    end

    test "a change to an unbounded parameter updates its number input", %{view: view} do
      :ok = Parameter.set(ParameterRobot, [:motion, :reach], Localize.Unit.new!(1.25, "meter"))

      settled_render(view)
      assert has_element?(view, ~s([id="param-number-motion.reach"] input[value="1.25"]))
    end
  end

  describe "refused writes" do
    setup %{conn: conn} do
      start_parameter_robot!()
      {:ok, view, _html} = live(conn, @tune)
      %{view: view}
    end

    test "shows the refusal rather than swallowing it", %{view: view} do
      html =
        view
        |> form(~s([id="param-number-motion.trim"]), %{"value" => "45"})
        |> render_change()

      assert html =~ "less than or equal to 30 degree"
    end

    test "clears the refusal once a write is accepted", %{view: view} do
      selector = ~s([id="param-number-motion.trim"])

      view |> form(selector, %{"value" => "45"}) |> render_change()
      html = view |> form(selector, %{"value" => "15"}) |> render_change()

      refute html =~ "bb-error-message"
    end
  end

  describe "changes this session" do
    setup %{conn: conn} do
      start_parameter_robot!()
      {:ok, view, _html} = live(conn, @tune)
      %{view: view}
    end

    test "start empty", %{view: view} do
      assert has_element?(view, "[data-role=param-changes]", "No parameters changed yet.")
      assert has_element?(view, "[data-role=param-revert-all][disabled]")
      assert has_element?(view, "[data-role=param-copy-config][disabled]")
    end

    test "list a parameter changed since the panel mounted", %{view: view} do
      :ok = Parameter.set(ParameterRobot, [:motion, :gain], 0.8)
      settled_render(view)

      assert has_element?(view, change("motion.gain"), "motion.gain")
      assert has_element?(view, change("motion.gain"), "0.5 →")
      assert has_element?(view, change("motion.gain") <> " strong", "0.8")
      assert has_element?(view, group("local:motion") <> " .bb-param-edited-count", "1 edited")
    end

    test "drop a parameter changed back to its value at mount", %{view: view} do
      :ok = Parameter.set(ParameterRobot, [:motion, :gain], 0.8)
      :ok = Parameter.set(ParameterRobot, [:motion, :gain], 0.5)
      settled_render(view)

      refute has_element?(view, change("motion.gain"))
    end

    test "revert sets a parameter back", %{view: view} do
      :ok = Parameter.set(ParameterRobot, [:motion, :gain], 0.8)
      settled_render(view)

      view |> element(change("motion.gain") <> " button", "Revert") |> render_click()

      assert {:ok, 0.5} = Parameter.get(ParameterRobot, [:motion, :gain])
      settled_render(view)
      refute has_element?(view, change("motion.gain"))
    end

    test "revert all sets every changed parameter back", %{view: view} do
      :ok = Parameter.set(ParameterRobot, [:motion, :gain], 0.8)
      :ok = Parameter.set(ParameterRobot, [:servos, :left_wheel, :pid, :kp], 4.0)
      settled_render(view)

      view |> element("[data-role=param-revert-all]") |> render_click()

      assert {:ok, 0.5} = Parameter.get(ParameterRobot, [:motion, :gain])
      assert {:ok, 2.0} = Parameter.get(ParameterRobot, [:servos, :left_wheel, :pid, :kp])
    end

    test "copy as config carries a param line for each change", %{view: view} do
      :ok = Parameter.set(ParameterRobot, [:motion, :gain], 0.8)
      :ok = Parameter.set(ParameterRobot, [:motion, :trim], Localize.Unit.new!(15.0, "degree"))
      :ok = Parameter.set(ParameterRobot, [:motion, :profile], :cubic)
      settled_render(view)

      [text] =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("[data-role=param-copy-config]")
        |> LazyHTML.attribute("data-text")

      assert text ==
               Enum.join(
                 [
                   "param :gain, default: 0.8",
                   "param :profile, default: :cubic",
                   "param :trim, default: ~u(15.0 degree)"
                 ],
                 "\n"
               )

      assert has_element?(view, "[data-role=param-copy-config][phx-hook=CopyText]")
    end
  end

  describe "remote parameters" do
    setup %{conn: conn} do
      start_parameter_robot!()
      {:ok, view, _html} = live(conn, @tune)
      select_group(view, "bridge:flight")
      %{view: view}
    end

    test "show their bridge's parameters", %{view: view} do
      assert has_element?(view, "[data-role=param-editor-title]", "flight")

      assert has_element?(
               view,
               ~s([id="param-text-PITCH_RATE_P"] input[name="value"][value="0.1"])
             )
    end

    test "writes go across the bridge and count as changes", %{view: view} do
      view
      |> form(~s([id="param-text-PITCH_RATE_P"]), %{"value" => "0.2"})
      |> render_change()

      assert {:ok, "0.2"} = Parameter.get_remote(ParameterRobot, :flight, "PITCH_RATE_P")
      assert has_element?(view, change("flight.PITCH_RATE_P"), "0.1 →")

      view |> element(change("flight.PITCH_RATE_P") <> " button", "Revert") |> render_click()

      assert {:ok, 0.1} = Parameter.get_remote(ParameterRobot, :flight, "PITCH_RATE_P")
      refute has_element?(view, change("flight.PITCH_RATE_P"))
    end

    test "refresh reloads them from the bridge", %{view: view} do
      :ok = Parameter.set_remote(ParameterRobot, :flight, "PITCH_RATE_P", 0.3)

      view |> element("[data-role=param-editor] button", "Refresh") |> render_click()

      assert has_element?(view, ~s([id="param-text-PITCH_RATE_P"] input[value="0.3"]))
      assert has_element?(view, change("flight.PITCH_RATE_P"), "0.1 →")
    end
  end

  describe "only" do
    setup do
      start_parameter_robot!()
      :ok
    end

    test "a top-level group name shows that group and those beneath it" do
      html = render_parameters(ParameterRobot, [:servos])

      assert html =~ ~s(data-group="local:servos.left_wheel.pid")
      refute html =~ ~s(data-group="local:motion")
      refute html =~ ~s(data-group="local:")
      refute html =~ ~s(data-group="bridge:flight")
      assert html =~ "1 param"
    end

    test "a path shows only that nested group" do
      html = render_parameters(ParameterRobot, [[:motion, :limits]])

      assert html =~ ~s(data-group="local:motion.limits")
      refute html =~ "motion.gain"
      assert html =~ "motion.limits.speed"
    end

    test "a bridge name shows only that bridge" do
      html = render_parameters(ParameterRobot, [:flight])

      assert html =~ ~s(data-group="bridge:flight")
      refute html =~ ~s(data-group="local:motion")
      assert html =~ "PITCH_RATE_P"
    end
  end

  # A change can arrive for a parameter the panel doesn't show — one outside
  # its `only`, or registered after it mounted.
  describe "a change to a parameter the panel doesn't show" do
    setup %{conn: conn} do
      start_supervised!(DashboardRobot)
      {:ok, view, _html} = live(conn, "/dashboard_robot?screen=monitor")
      %{view: view}
    end

    test "is ignored", %{view: view} do
      :ok = Parameter.set(DashboardRobot, [:lights, :on], true)

      settled_render(view)

      assert has_element?(
               view,
               ~s([data-panel=monitor-parameters] [id="param-number-motion.limits.speed"])
             )

      refute has_element?(view, ~s([phx-value-path="lights.on"]))
    end
  end

  # Both of the dev robot's groups open with a slider, so switching from
  # `:balance` to `:drive` patches a slider row into a slider row.
  describe "switching groups" do
    setup %{conn: conn} do
      start_supervised!(Dev.TestRobot)
      {:ok, view, _html} = live(conn, "/dev_robot?screen=tune")
      select_group(view, "local:drive")
      %{view: view}
    end

    test "each row's inputs belong to the parameter it names", %{view: view} do
      assert has_element?(
               view,
               ~s([id="param-range-drive.authority"] input[name="path"][value="drive.authority"])
             )

      refute has_element?(view, ~s([id="slider-balance.catch_angle"]))
    end

    test "the slider on the new group writes to its own parameter", %{view: view} do
      view
      |> form(~s([id="param-range-drive.authority"]), %{"value" => "5"})
      |> render_change()

      assert {:ok, %Localize.Unit{value: 5.0, name: "degree"}} =
               Parameter.get(Dev.TestRobot, [:drive, :authority])

      assert {:ok, %Localize.Unit{value: 2, name: "degree"}} =
               Parameter.get(Dev.TestRobot, [:balance, :catch_angle])
    end
  end

  defp group(encoded), do: ~s([data-role=param-group][data-group="#{encoded}"])
  defp row(path), do: ~s([data-role=param-row][data-param="#{path}"])
  defp change(label), do: ~s([data-role=param-change][data-param="#{label}"])

  defp select_group(view, encoded) do
    view |> element(group(encoded) <> " .bb-param-group-button") |> render_click()
  end

  defp search(view, query) do
    view
    |> form("[data-role=param-groups] form", %{"query" => query})
    |> render_change()
  end

  defp render_parameters(robot_module, only \\ :all) do
    render_component(Parameters,
      id: "parameters",
      title: "Parameters",
      robot_module: robot_module,
      only: only
    )
  end

  # `Parameter.set/3` is a call into the runtime, which publishes the change
  # before it replies, so by the time a write returns the notification is
  # already in the dashboard's mailbox. The dashboard hands it to the widget
  # with `send_update/2`, a message to itself, so it takes two calls to be
  # behind the re-render: the first queues behind the notification, during
  # which the update is sent, and the second queues behind the update.
  defp settled_render(view) do
    render(view)
    render(view)
  end

  defp start_parameter_robot! do
    start_supervised!(ParameterRobot)

    ParameterRobot
    |> BB.Process.whereis(:flight)
    |> ParameterBridge.set_remote_params(%{"PITCH_RATE_P" => 0.1})
  end
end
