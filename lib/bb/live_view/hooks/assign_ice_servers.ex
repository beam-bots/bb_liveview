# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Hooks.AssignIceServers do
  @moduledoc false

  # Applied by the `bb_dashboard/2` router macro. An `{module, function,
  # args}` is called on every mount, for TURN credentials that are read at
  # runtime or expire, which a list written into the router would bake into
  # the compiled application.

  import Phoenix.Component

  @doc false
  def on_mount({module, function, args}, _params, _session, socket) do
    {:cont, assign(socket, :ice_servers, apply(module, function, args))}
  end

  def on_mount(ice_servers, _params, _session, socket) when is_list(ice_servers) do
    {:cont, assign(socket, :ice_servers, ice_servers)}
  end
end
