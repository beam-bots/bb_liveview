# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule DevWeb.KitchenSinkPanel do
  @moduledoc """
  A host-supplied panel, declared with `panel` in the dev robot's dashboard:
  it shows the options it was given and keeps a little state of its own.
  """
  use Phoenix.LiveComponent

  @impl Phoenix.LiveComponent
  def mount(socket), do: {:ok, assign(socket, :clicks, 0)}

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <div>
      <p>{@greeting}</p>
      <p class="bb-empty-state-message">Robot module: <code>{inspect(@robot_module)}</code></p>
      <button type="button" class="bb-button" phx-click="click" phx-target={@myself}>
        Clicked {@clicks} times
      </button>
    </div>
    """
  end

  @impl Phoenix.LiveComponent
  def handle_event("click", _params, socket), do: {:noreply, update(socket, :clicks, &(&1 + 1))}
end
