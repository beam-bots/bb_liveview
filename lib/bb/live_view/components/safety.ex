# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.Safety do
  @moduledoc false

  # The safety pill in the dashboard's status strip: the robot's safety state
  # and the one action that state allows.
  #
  # | State | Shows | Action |
  # |---|---|---|
  # | `:disarmed` | Disarmed | Arm |
  # | `:armed` | Armed | Disarm |
  # | `:disarming` | Disarming | — |
  # | `:error` | Error | Force disarm…, then Confirm |
  #
  # `:error` is latched by a disarm that failed or by a topology supervisor that
  # gave up; `BB.Safety` doesn't say which, so neither does the pill.
  #
  # The state is always read from `BB.Safety.state/1`. A `[:state_machine]`
  # transition can name an operational state such as `:idle` or `:executing`,
  # which says nothing about whether the robot is armed, so send this component
  # `event: :state_changed` on every transition and it re-reads.
  #
  # Arming and disarming can take a while — either may run a command, such as
  # homing — so both run asynchronously and the pill says so meanwhile.

  use Phoenix.LiveComponent

  @impl Phoenix.LiveComponent
  def mount(socket) do
    {:ok,
     assign(socket,
       state: :disarmed,
       busy: nil,
       error_message: nil,
       show_force_confirm: false
     )}
  end

  @impl Phoenix.LiveComponent
  def update(%{event: :state_changed}, socket), do: {:ok, refresh(socket)}

  def update(%{robot_module: robot_module} = assigns, socket) do
    changed? = socket.assigns[:robot_module] != robot_module
    socket = assign(socket, assigns)

    {:ok, if(changed?, do: refresh(socket), else: socket)}
  end

  def update(assigns, socket) do
    {:ok, assign(socket, assigns)}
  end

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div
      class={["bb-safety", "bb-safety-#{@state}"]}
      data-role="safety"
      data-state={@state}
      title={if @state == :error, do: "The robot stopped after a fault and may not be safe. Check the hardware before force disarming."}
    >
      <span class="bb-safety-text" data-role="safety-status">{label(@state, @busy, @show_force_confirm)}</span>

      <button
        :if={@state == :disarmed}
        type="button"
        class="bb-button bb-button-primary"
        phx-click="arm"
        phx-target={@myself}
        disabled={@busy != nil}
      >
        Arm
      </button>

      <button
        :if={@state == :armed}
        type="button"
        class="bb-button bb-safety-disarm"
        phx-click="disarm"
        phx-target={@myself}
        disabled={@busy != nil}
      >
        Disarm
      </button>

      <button
        :if={@state == :error and not @show_force_confirm}
        type="button"
        class="bb-button bb-safety-force"
        phx-click="show_force_confirm"
        phx-target={@myself}
        disabled={@busy != nil}
      >
        Force disarm…
      </button>

      <span :if={@show_force_confirm} class="bb-safety-confirm">
        <button
          type="button"
          class="bb-button bb-safety-force"
          title="Force disarm may leave hardware in an unsafe state"
          phx-click="force_disarm"
          phx-target={@myself}
        >
          Confirm
        </button>
        <button
          type="button"
          class="bb-button bb-icon-button bb-safety-cancel"
          title="Cancel"
          aria-label="Cancel force disarm"
          phx-click="cancel_force_confirm"
          phx-target={@myself}
        >
          ×
        </button>
      </span>

      <div :if={@error_message} class="bb-error-message bb-safety-message" role="alert">
        <span class="bb-error-icon">!</span>
        <span>{@error_message}</span>
        <button
          type="button"
          class="bb-button bb-button-small"
          phx-click="dismiss_error"
          phx-target={@myself}
        >
          Dismiss
        </button>
      </div>
    </div>
    """
  end

  @impl Phoenix.LiveComponent
  def handle_event("arm", _params, socket), do: {:noreply, act(socket, :arm)}
  def handle_event("disarm", _params, socket), do: {:noreply, act(socket, :disarm)}
  def handle_event("force_disarm", _params, socket), do: {:noreply, act(socket, :force_disarm)}

  def handle_event("show_force_confirm", _params, socket) do
    {:noreply, assign(socket, :show_force_confirm, true)}
  end

  def handle_event("cancel_force_confirm", _params, socket) do
    {:noreply, assign(socket, :show_force_confirm, false)}
  end

  def handle_event("dismiss_error", _params, socket) do
    {:noreply, assign(socket, :error_message, nil)}
  end

  @impl Phoenix.LiveComponent
  def handle_async(action, {:ok, :ok}, socket) when action in [:arm, :disarm, :force_disarm] do
    {:noreply, socket |> assign(busy: nil) |> refresh()}
  end

  def handle_async(action, {:ok, {:error, reason}}, socket) do
    {:noreply, failed(socket, action, inspect(reason))}
  end

  def handle_async(action, {:exit, reason}, socket) do
    {:noreply, failed(socket, action, Exception.format_exit(reason))}
  end

  defp act(socket, action) do
    robot = socket.assigns.robot_module

    if valid_robot?(robot) do
      socket
      |> assign(busy: action, error_message: nil, show_force_confirm: false)
      |> start_async(action, fn -> apply(BB.Safety, action, [robot]) end)
    else
      assign(socket, error_message: "No valid robot connected", show_force_confirm: false)
    end
  end

  defp failed(socket, action, reason) do
    socket
    |> assign(busy: nil, error_message: "#{action_name(action)} failed: #{reason}")
    |> refresh()
  end

  defp action_name(:arm), do: "Arm"
  defp action_name(:disarm), do: "Disarm"
  defp action_name(:force_disarm), do: "Force disarm"

  defp label(_state, :arm, _confirm), do: "Arming…"
  defp label(_state, :disarm, _confirm), do: "Disarming…"
  defp label(_state, :force_disarm, _confirm), do: "Force disarming…"
  defp label(:error, nil, true), do: "Force disarm?"
  defp label(:error, nil, false), do: "Error"
  defp label(:disarming, nil, _confirm), do: "Disarming…"

  defp label(state, nil, _confirm) do
    state
    |> Atom.to_string()
    |> String.capitalize()
  end

  defp refresh(socket) do
    robot = socket.assigns[:robot_module]

    state =
      if valid_robot?(robot) do
        safety_state(robot)
      else
        :disarmed
      end

    assign(socket,
      state: state,
      show_force_confirm: socket.assigns.show_force_confirm and state == :error
    )
  end

  defp safety_state(robot) do
    BB.Safety.state(robot)
  rescue
    ArgumentError -> :disarmed
  end

  defp valid_robot?(robot_module) when is_atom(robot_module) and not is_nil(robot_module) do
    function_exported?(robot_module, :robot, 0) and
      function_exported?(robot_module, :spark_dsl_config, 0)
  end

  defp valid_robot?(_), do: false
end
