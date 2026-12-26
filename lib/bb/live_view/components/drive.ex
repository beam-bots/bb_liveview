# SPDX-FileCopyrightText: 2026 Lars Wikman
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.Drive do
  @moduledoc false

  # LiveComponent for hold-to-drive; see `BB.LiveView.Drive`.
  #
  # Driving is off until the user takes control, so the arrow keys keep their
  # usual job on the rest of the page. In control, the `DrivePad` hook turns
  # held keys (arrows, or WASD by position on any keyboard layout) and presses
  # on the on-screen pad into `"drive"` ticks, and a `"drive_stop"` when the
  # last one is let go. Releasing control, with the button or Esc, stops the
  # robot too.
  #
  # Control can only be taken while the robot is armed, and a disarm releases
  # it, calling `stop`, so arming again never resumes driving by itself and a
  # `publish` that latched a speed somewhere other than an actuator is
  # stopped. Taking control and each tick ask `BB.Safety` rather than reading
  # `@armed`, which follows the state machine's messages and so lags a disarm
  # (and could be stale in a page that sends events of its own).

  use Phoenix.LiveComponent

  alias BB.LiveView.Drive

  @impl Phoenix.LiveComponent
  def mount(socket) do
    {:ok, assign(socket, in_control: false, throttle: 0.0, turn: 0.0)}
  end

  @impl Phoenix.LiveComponent
  def update(%{event: {:armed_changed, false}}, %{assigns: %{in_control: true}} = socket) do
    {:ok, socket |> release() |> assign(:armed, false)}
  end

  def update(%{event: {:armed_changed, armed}}, socket) do
    {:ok, assign(socket, :armed, armed)}
  end

  def update(assigns, socket) do
    socket = assign(socket, assigns)

    {:ok,
     socket
     |> assign_new(:available, fn -> Drive.available?(socket.assigns.drive) end)
     |> assign_new(:armed, fn -> armed?(socket.assigns.robot_module) end)}
  end

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div
      id={@id}
      class="bb-drive"
      phx-hook="DrivePad"
      phx-target={@myself}
      data-in-control={to_string(@in_control)}
      data-rate={@drive.rate}
    >
      <div class="bb-panel-header">
        <h2 class="bb-panel-title">{@title}</h2>
        <div class="bb-panel-actions">
          <button
            type="button"
            class={["bb-button", @in_control && "bb-button-primary"]}
            aria-pressed={to_string(@in_control)}
            data-role="drive-control"
            phx-click="toggle_control"
            phx-target={@myself}
            disabled={not @available or (not @armed and not @in_control)}
          >
            {if @in_control, do: "Release", else: "Take control"}
          </button>
        </div>
      </div>

      <div class="bb-panel-body bb-drive-body">
        <div :if={not @available} class="bb-error-message" role="alert">
          <span class="bb-error-icon">!</span>
          <span>Drive functions not found: {format_mfa(@drive.publish, 3)}, {format_mfa(@drive.stop, 1)}</span>
        </div>

        <%!-- The hook enables these and marks the held ones, so the server
              leaves them alone. --%>
        <div id={"#{@id}-pad"} class="bb-drive-pad" phx-update="ignore">
          <button
            :for={{key, class, label, symbol, letter} <- pad_keys()}
            type="button"
            class={["bb-drive-key", class]}
            data-drive-key={key}
            aria-label={label}
            disabled
          >
            <span aria-hidden="true">{symbol}</span>
            <span class="bb-drive-keycap" aria-hidden="true">{letter}</span>
          </button>
        </div>

        <div class="bb-drive-bars">
          <.bar name="Throttle" value={@throttle} />
          <.bar name="Turn" value={@turn} />
        </div>
      </div>

      <p class="bb-drive-note" data-role="drive-note" role="status">{note(@armed, @in_control)}</p>
    </div>
    """
  end

  attr(:name, :string, required: true)
  attr(:value, :float, required: true)

  defp bar(assigns) do
    ~H"""
    <div class="bb-drive-bar" data-role="drive-bar" data-name={@name}>
      <div class="bb-drive-bar-label">
        <span>{@name}</span>
        <span class="bb-mono" data-role="drive-value">{format_value(@value)}</span>
      </div>
      <div class="bb-drive-bar-track">
        <span class="bb-drive-bar-fill" style={bar_style(@value)}></span>
      </div>
    </div>
    """
  end

  @impl Phoenix.LiveComponent
  def handle_event("toggle_control", _params, %{assigns: %{in_control: true}} = socket) do
    {:noreply, release(socket)}
  end

  def handle_event("toggle_control", _params, socket) do
    armed = armed?(socket.assigns.robot_module)
    {:noreply, assign(socket, in_control: armed, armed: armed)}
  end

  def handle_event("release_control", _params, %{assigns: %{in_control: true}} = socket) do
    {:noreply, release(socket)}
  end

  def handle_event("release_control", _params, socket), do: {:noreply, socket}

  def handle_event("drive", %{"throttle" => throttle, "turn" => turn}, socket)
      when is_number(throttle) and is_number(turn) do
    %{in_control: in_control, drive: drive, robot_module: robot} = socket.assigns

    cond do
      not in_control ->
        {:noreply, socket}

      armed?(robot) ->
        {throttle, turn} = Drive.tick(drive, robot, throttle, turn)
        {:noreply, assign(socket, armed: true, throttle: throttle, turn: turn)}

      true ->
        {:noreply, socket |> release() |> assign(:armed, false)}
    end
  end

  def handle_event("drive", _params, socket), do: {:noreply, socket}

  def handle_event("drive_stop", _params, socket) do
    if socket.assigns.in_control do
      Drive.stop(socket.assigns.drive, socket.assigns.robot_module)
    end

    {:noreply, assign(socket, throttle: 0.0, turn: 0.0)}
  end

  defp release(socket) do
    Drive.stop(socket.assigns.drive, socket.assigns.robot_module)
    assign(socket, in_control: false, throttle: 0.0, turn: 0.0)
  end

  defp pad_keys do
    [
      {"up", "bb-drive-up", "Forward", "▲", "W"},
      {"left", "bb-drive-left", "Left", "◀", "A"},
      {"down", "bb-drive-down", "Reverse", "▼", "S"},
      {"right", "bb-drive-right", "Right", "▶", "D"}
    ]
  end

  defp note(false, _in_control), do: "Arm the robot to drive."
  defp note(true, false), do: "Take control, then hold W A S D or the arrow keys."
  defp note(true, true), do: "You have control. Press Esc or Release to let go."

  defp bar_style(value) do
    fraction = value |> max(-1.0) |> min(1.0)
    left = 50 + min(fraction, 0.0) * 50
    "left: #{left}%; width: #{abs(fraction) * 50}%"
  end

  defp armed?(robot_module) do
    BB.Safety.armed?(robot_module)
  rescue
    _ -> false
  end

  defp format_value(value) when value < 0, do: "−" <> format_magnitude(value)
  defp format_value(value), do: "+" <> format_magnitude(value)

  defp format_magnitude(value), do: :erlang.float_to_binary(abs(value) * 1.0, decimals: 2)

  defp format_mfa({module, function}, arity), do: "#{inspect(module)}.#{function}/#{arity}"
end
