# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView do
  @moduledoc """
  Interactive LiveView-based dashboard for Beam Bots-powered robots.

  BB.LiveView provides a self-contained dashboard that can be mounted into any
  Phoenix application with a single router macro.

  ## Quick Start

  Run `mix igniter.install bb_liveview`, or follow the README's Quick Start
  to mount the dashboard and serve its assets by hand. See
  `BB.LiveView.Router` for the mount's options.

  ## Features

  The dashboard provides:

  - **Screens**: Operate, Tune and Events by default, or your own screens
    and panels from the robot's `dashboard` section (see
    `BB.LiveView.Dashboard`)
  - **Safety Controls**: Arm/disarm the robot with real-time status
  - **Joint Control**: Slider controls for all movable joints
  - **3D Visualisation**: Interactive Three.js robot viewer
  - **Drive**: Hold-to-drive from a `drive` panel (see `BB.LiveView.Drive`)
  - **Cameras**: Live previews over WebRTC, with the optional
    `bb_camera_webrtc` package
  - **Event Stream**: Real-time PubSub message monitoring
  - **Command Execution**: Execute robot commands with dynamic forms
  - **Parameters**: Edit robot parameters with type-aware inputs
  - **Sensor Panels**: Power, battery, IMU and range readings, and your own
    panels written with `BB.LiveView.Panel`

  ## Multiple Robots

  You can mount multiple dashboards for different robots:

      bb_dashboard "/arm", robot: ArmRobot
      bb_dashboard "/base", robot: BaseRobot

  ## Authentication

  Protect the dashboard using standard Phoenix pipelines:

      pipeline :admin do
        plug MyApp.RequireAdmin
      end

      scope "/admin" do
        pipe_through [:browser, :admin]
        bb_dashboard "/robot", robot: MyRobot
      end
  """
end
