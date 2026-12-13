# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.RunningCommands do
  @moduledoc false

  # The running-commands box in the dashboard's status strip: the oldest
  # command still running, how long it has run, how many more there are, and a
  # button to cancel it.
  #
  # It reads `BB.Command.list/1` rather than tracking what this dashboard
  # started, so commands started by automation, another dashboard or IEx can be
  # cancelled too. Send it `event: :commands_changed` on every `[:command]`
  # message and on every state transition — a command pre-empted by another's
  # `cancel:` option publishes nothing when it stops.

  use Phoenix.LiveComponent

  @impl Phoenix.LiveComponent
  def mount(socket) do
    {:ok, assign(socket, running: [])}
  end

  @impl Phoenix.LiveComponent
  def update(%{event: :commands_changed}, socket), do: {:ok, refresh(socket)}

  def update(assigns, socket) do
    {:ok, socket |> assign(assigns) |> refresh()}
  end

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div
      class={["bb-running", @running != [] && "bb-running-active"]}
      data-role="running-commands"
      title={tooltip(@running)}
    >
      <span :if={@running == []} class="bb-running-value">Idle</span>

      <%= if first = List.first(@running) do %>
        <span class="bb-running-value" data-role="running-command">
          {first.name} ·
          <span
            id={"#{@id}-elapsed-#{first.execution_id}"}
            phx-hook="Elapsed"
            phx-update="ignore"
            data-since={DateTime.to_iso8601(first.started_at)}
          >
            {Calendar.strftime(first.started_at, "%H:%M:%S")}
          </span>
        </span>
        <span :if={length(@running) > 1} class="bb-running-more" title={tooltip(tl(@running))}>
          +{length(@running) - 1}
        </span>
        <button
          type="button"
          class="bb-button bb-icon-button"
          title={"Cancel #{first.name}"}
          aria-label={"Cancel #{first.name}"}
          phx-click="cancel"
          phx-value-execution-id={first.execution_id}
          phx-target={@myself}
        >
          ×
        </button>
      <% end %>
    </div>
    """
  end

  @impl Phoenix.LiveComponent
  def handle_event("cancel", %{"execution-id" => execution_id}, socket) do
    BB.Command.cancel(socket.assigns.robot_module, execution_id)
    {:noreply, refresh(socket)}
  end

  defp refresh(socket) do
    assign(socket, :running, list(socket.assigns[:robot_module]))
  end

  defp list(robot) when is_atom(robot) and not is_nil(robot) do
    if function_exported?(robot, :spark_dsl_config, 0) do
      robot
      |> BB.Command.list()
      |> Enum.sort_by(& &1.started_at, DateTime)
      |> Enum.map(&%{&1 | execution_id: BB.Command.encode_execution_id(&1.execution_id)})
    else
      []
    end
  rescue
    # The robot isn't running, so neither is its command registry.
    ArgumentError -> []
  end

  defp list(_robot), do: []

  defp tooltip([]), do: "No commands running"
  defp tooltip(running), do: Enum.map_join(running, ", ", &to_string(&1.name))
end
