# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.JointControl do
  @moduledoc false

  # LiveComponent for controlling robot joint positions.
  #
  # Shows a compact row per joint: its name and type, its current position
  # (updated in real time), and a slider between its limits for setting a target.
  # `only` picks the joints: `:all` movable joints by name, or a list of joint
  # names shown in that order. Either way only revolute, continuous and prismatic
  # joints get a slider; a floating or planar joint has no single position to set.
  #
  # Controls are only enabled when the robot is armed. Moving a slider waits for
  # the actuator to accept the command and shows the refusal if it doesn't, so a
  # joint that isn't moving says why.

  use Phoenix.LiveComponent

  alias BB.Message
  alias BB.Robot.Runtime, as: RobotRuntime

  # A drag is a stream of targets of which only the latest matters, so waiting
  # `BB.Actuator.set_position/4`'s default five seconds for one of them would
  # cost more than the answer is worth.
  @command_timeout_ms 250

  @impl Phoenix.LiveComponent
  def mount(socket) do
    {:ok,
     assign(socket,
       joints: [],
       only: :all,
       armed: false,
       error_message: nil
     )}
  end

  @impl Phoenix.LiveComponent
  def update(%{event: {:positions_updated, positions}}, socket) do
    updated_joints =
      Enum.map(socket.assigns.joints, fn joint ->
        case Map.get(positions, joint.name) do
          nil -> joint
          pos -> %{joint | position: pos}
        end
      end)

    {:ok, assign(socket, :joints, updated_joints)}
  end

  def update(%{event: {:armed_changed, armed}}, socket) do
    {:ok, assign(socket, :armed, armed)}
  end

  def update(%{robot_module: robot_module} = assigns, socket) do
    socket =
      if socket.assigns[:robot_module] != robot_module do
        case load_robot_data(robot_module) do
          {:ok, robot_struct, positions, armed} ->
            only = Map.get(assigns, :only, socket.assigns.only)
            joints = build_joint_data(robot_struct, positions, only)

            socket
            |> assign(:robot_module, robot_module)
            |> assign(:robot_struct, robot_struct)
            |> assign(:joints, joints)
            |> assign(:armed, armed)

          :error ->
            assign(socket, :robot_module, robot_module)
        end
      else
        socket
      end

    {:ok, assign(socket, assigns)}
  end

  def update(assigns, socket) do
    {:ok, assign(socket, assigns)}
  end

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div class="bb-joint-control">
      <div class="bb-panel-header">
        <h2 class="bb-panel-title">{@title}</h2>
      </div>

      <div class="bb-panel-body">
        <div :if={@error_message} class="bb-error-message" role="alert">
          <span class="bb-error-icon">!</span>
          <span>{@error_message}</span>
        </div>

        <div :if={@joints == []} class="bb-empty-state">
          <p class="bb-empty-state-message">No movable joints found</p>
        </div>

        <p :if={@joints != [] and not @armed} class="bb-joint-hint" data-role="joints-hint">
          Arm the robot to move joints.
        </p>

        <ul :if={@joints != []} class="bb-joint-list">
          <li
            :for={joint <- @joints}
            class="bb-joint"
            data-role="joint"
            data-joint={joint.name}
            data-simulated={to_string(joint.actuator == nil)}
          >
            <div class="bb-joint-heading">
              <span class="bb-joint-name bb-mono">{joint.name}</span>
              <span :if={joint.actuator == nil} class="bb-badge bb-badge-warning bb-joint-sim" title="No actuator: moves are simulated">
                sim
              </span>
              <span class="bb-joint-type">{joint.type}</span>
              <span class="bb-joint-value bb-mono" data-role="joint-position">
                {format_position(joint.position, joint.type)}
              </span>
            </div>
            <form
              id={"bb-set-position-#{joint.name}"}
              class="bb-joint-slider"
              phx-change="set_position"
              phx-target={@myself}
            >
              <input type="hidden" name="joint" value={joint.name} />
              <input
                type="range"
                name="value"
                class="bb-slider"
                aria-label={"#{joint.name} target"}
                min={slider_min(joint)}
                max={slider_max(joint)}
                step={slider_step(joint)}
                value={joint.position}
                disabled={not @armed}
                phx-debounce="16"
              />
              <span class="bb-joint-limit bb-mono">{format_limit(joint.lower_limit, joint.type)}</span>
              <span class="bb-joint-limit bb-mono">{format_limit(joint.upper_limit, joint.type)}</span>
            </form>
          </li>
        </ul>
      </div>
    </div>
    """
  end

  @impl Phoenix.LiveComponent
  def handle_event("set_position", %{"joint" => joint_name, "value" => value}, socket) do
    {position, ""} = Float.parse(value)
    joint_atom = String.to_existing_atom(joint_name)

    {:noreply, set_position(socket, joint_atom, position)}
  end

  defp set_position(socket, joint_name, position) do
    if valid_robot?(socket.assigns.robot_module) do
      case find_joint(socket.assigns.joints, joint_name) do
        nil -> socket
        %{actuator: nil} -> send_simulated_position(socket, joint_name, position)
        joint -> send_position_command(socket, joint.actuator, position)
      end
    else
      assign(socket, :error_message, "No valid robot connected")
    end
  end

  defp build_joint_data(robot_struct, positions, only) do
    robot_struct
    |> select_joints(only)
    |> Enum.map(fn {name, joint} ->
      %{
        name: name,
        type: joint.type,
        position: Map.get(positions, name, 0.0),
        lower_limit: get_limit(joint, :lower),
        upper_limit: get_limit(joint, :upper),
        actuator: find_actuator_for_joint(robot_struct, name)
      }
    end)
  end

  defp select_joints(robot_struct, :all) do
    robot_struct.joints
    |> Enum.filter(fn {_name, joint} -> movable_joint?(joint) end)
    |> Enum.sort_by(fn {name, _joint} -> name end)
  end

  defp select_joints(robot_struct, names) do
    names
    |> Enum.map(&{&1, Map.fetch!(robot_struct.joints, &1)})
    |> Enum.filter(fn {_name, joint} -> movable_joint?(joint) end)
  end

  defp movable_joint?(joint) do
    joint.type in [:revolute, :continuous, :prismatic]
  end

  defp get_limit(joint, which) do
    case joint.limits do
      nil -> nil
      limits -> Map.get(limits, which)
    end
  end

  defp find_actuator_for_joint(robot_struct, joint_name) do
    robot_struct.actuators
    |> Enum.find(fn {_name, info} -> info.joint == joint_name end)
    |> case do
      {actuator_name, _info} -> actuator_name
      nil -> nil
    end
  end

  defp find_joint(joints, name), do: Enum.find(joints, fn j -> j.name == name end)

  defp send_position_command(socket, actuator_name, position) do
    assign(socket, :error_message, refusal(socket.assigns.robot_module, actuator_name, position))
  end

  defp refusal(robot, actuator_name, position) do
    case BB.Actuator.set_position(robot, actuator_name, position, timeout: @command_timeout_ms) do
      :ok -> nil
      {:error, reason} when is_exception(reason) -> Exception.message(reason)
      {:error, reason} -> inspect(reason)
    end
  catch
    # An actuator that crashes while handling the command exits the caller, and
    # would take the dashboard down with it.
    :exit, _reason ->
      "#{inspect(actuator_name)} failed while handling the command"
  end

  defp send_simulated_position(socket, _joint_name, _position) when not socket.assigns.armed do
    assign(socket, :error_message, "Robot must be armed to control joints")
  end

  defp send_simulated_position(socket, joint_name, position) do
    updated_joints =
      Enum.map(socket.assigns.joints, fn joint ->
        if joint.name == joint_name do
          %{joint | position: position}
        else
          joint
        end
      end)

    # Notify parent directly for immediate visualisation update
    send(self(), {:joint_position_changed, %{joint_name => position}})

    # Also publish to PubSub for other subscribers
    {:ok, msg} =
      Message.new(BB.Message.Sensor.JointState, :simulated,
        names: [joint_name],
        positions: [position * 1.0],
        velocities: [0.0],
        efforts: [0.0]
      )

    {:ok, joint_path} = BB.Robot.path_to(socket.assigns.robot_struct, joint_name)
    BB.publish(socket.assigns.robot_module, [:sensor | joint_path], msg)

    assign(socket, :joints, updated_joints)
  end

  defp format_position(pos, _type) when is_nil(pos), do: "N/A"

  defp format_position(pos, :prismatic) do
    "#{Float.round(pos * 1000, 1)} mm"
  end

  defp format_position(pos, _type) do
    degrees = pos * 180 / :math.pi()
    "#{Float.round(degrees, 1)}°"
  end

  defp format_limit(nil, _type), do: "∞"

  defp format_limit(limit, :prismatic) do
    "#{round(limit * 1000)} mm"
  end

  defp format_limit(limit, _type) do
    "#{round(limit * 180 / :math.pi())}°"
  end

  defp slider_min(%{lower_limit: nil}), do: -:math.pi()
  defp slider_min(%{lower_limit: limit}), do: limit

  defp slider_max(%{upper_limit: nil}), do: :math.pi()
  defp slider_max(%{upper_limit: limit}), do: limit

  defp slider_step(joint) do
    min = slider_min(joint)
    max = slider_max(joint)
    (max - min) / 100
  end

  defp load_robot_data(robot_module) do
    if valid_robot?(robot_module) do
      try do
        robot_struct = RobotRuntime.get_robot(robot_module)
        positions = RobotRuntime.configurations(robot_module)
        armed = BB.Safety.armed?(robot_module)
        {:ok, robot_struct, positions, armed}
      rescue
        ArgumentError -> :error
      end
    else
      :error
    end
  end

  defp valid_robot?(robot_module) when is_atom(robot_module) do
    function_exported?(robot_module, :robot, 0) and
      function_exported?(robot_module, :spark_dsl_config, 0)
  end

  defp valid_robot?(_), do: false
end
