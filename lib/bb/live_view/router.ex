# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Router do
  @moduledoc """
  Provides router helpers for mounting the BB Dashboard.

  ## Usage

  In your Phoenix router:

      import BB.LiveView.Router

      scope "/" do
        pipe_through :browser
        bb_dashboard "/robot", robot: MyRobot
      end

  The dashboard can be mounted multiple times at different paths for different robots:

      bb_dashboard "/arm", robot: ArmRobot
      bb_dashboard "/base", robot: BaseRobot

  ## Assets

  The dashboard loads its JavaScript and CSS from `/__bb_assets__/` at the
  root of the site, wherever it is mounted. Serve them from the endpoint,
  before `Plug.Session`:

      plug Plug.Static, at: "/__bb_assets__", from: {:bb_liveview, "priv/static"}, gzip: false

  `mix igniter.install bb_liveview` adds this. See
  [How the dashboard's assets are served](how-dashboard-assets-are-served.html).

  ## Options

    * `:robot` - Required. The robot module to control. Must define a `robot/0` function.
    * `:ice_servers` - Optional. STUN and TURN servers for camera previews,
      given to both the robot's end of each WebRTC connection and the
      browser's. None by default, which is right for a browser on the robot's
      own network. A list of maps such as
      `%{urls: "turn:turn.example.com:3478", username: "robot", credential: "secret"}`,
      or a `{module, function, args}` returning one, called each time the
      dashboard mounts — use that for credentials read at runtime.

  ## Cameras

  Camera previews play over WebRTC, with signalling carried by the dashboard's
  own LiveView socket — so they pass through whatever pipeline guards the
  dashboard and there is no extra route to protect. They need the optional
  `bb_camera_webrtc` package; see the "Preview cameras" guide.

  ## Authentication

  Protect the dashboard using standard Phoenix pipelines:

      pipeline :admin do
        plug MyAppWeb.RequireAdmin
      end

      scope "/admin" do
        pipe_through [:browser, :admin]
        bb_dashboard "/robot", robot: MyRobot
      end
  """

  @doc """
  Defines routes for mounting the BB Dashboard at the given path.

  See the module documentation for usage examples. Raises when the router
  compiles if given an option not listed there, except `:drive`, which
  `bb_dashboard` took before 0.7.0: that is warned about and ignored.
  """
  defmacro bb_dashboard(path, opts) do
    quote bind_quoted: binding() do
      BB.LiveView.Router.validate_options!(opts, __ENV__)
      robot = Keyword.fetch!(opts, :robot)
      ice_servers = Keyword.get(opts, :ice_servers, [])

      scope path, alias: false, as: false do
        import Phoenix.LiveView.Router, only: [live: 3, live: 4, live_session: 3]

        # Asset routes
        get(
          "/__bb_assets__/:file",
          BB.LiveView.Plugs.Static,
          :call,
          as: :bb_dashboard_asset,
          private: %{bb_dashboard_asset: true}
        )

        live_session :"bb_dashboard_#{robot}",
          on_mount: [
            {BB.LiveView.Hooks.AssignRobot, robot},
            {BB.LiveView.Hooks.AssignIceServers, ice_servers}
          ],
          root_layout: {BB.LiveView.Layouts, :root} do
          live("/", BB.LiveView.DashboardLive, :index)
        end
      end
    end
  end

  @doc false
  @spec validate_options!(keyword(), Macro.Env.t()) :: :ok
  def validate_options!(opts, env) do
    Enum.each(opts, fn {key, _value} -> validate_option!(key, env) end)
  end

  defp validate_option!(key, _env) when key in [:robot, :ice_servers], do: :ok

  # A warning, not an error: `mix igniter.upgrade` compiles the project
  # before it runs the upgrader that moves `drive:` out of the router.
  defp validate_option!(:drive, env) do
    IO.warn(
      """
      bb_dashboard no longer takes `:drive`, and ignores it. Add a `drive` panel
      with the same options to the robot's `dashboard` section instead, or run
      `mix igniter.apply_upgrades bb_liveview:0.6.2:0.7.0` to move it there; see
      `BB.LiveView.Drive`.
      """,
      env
    )
  end

  defp validate_option!(key, _env) do
    raise ArgumentError,
          "bb_dashboard got an unknown option `#{inspect(key)}`; " <>
            "it takes `:robot` and `:ice_servers`"
  end
end
