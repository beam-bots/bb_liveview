# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule DevWeb.KitchenSinkPanel do
  @moduledoc false

  # A host-supplied panel, declared with `panel` in the dev robot's dashboard:
  # it shows the options it was given and keeps a little state of its own.

  use BB.LiveView.Panel

  @impl BB.LiveView.Panel
  def options_schema, do: [greeting: [type: :string, required: true]]

  @impl Phoenix.LiveComponent
  def mount(socket), do: {:ok, assign(socket, :clicks, 0)}

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div>
      <.panel title={@title}>
        <:action>
          <.button phx-click="click" phx-target={@myself}>Clicked {@clicks} times</.button>
        </:action>
        <p>{@greeting}</p>
        <p class="bb-empty-state-message">Robot module: <code>{inspect(@robot_module)}</code></p>
      </.panel>
    </div>
    """
  end

  @impl Phoenix.LiveComponent
  def handle_event("click", _params, socket), do: {:noreply, update(socket, :clicks, &(&1 + 1))}
end
