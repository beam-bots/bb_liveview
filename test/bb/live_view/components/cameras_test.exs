# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.CamerasTest do
  use BB.LiveView.CameraCase

  import Phoenix.LiveViewTest,
    only: [
      assert_push_event: 3,
      element: 2,
      has_element?: 2,
      live: 2,
      live_isolated: 3,
      render: 1,
      render_click: 1,
      render_hook: 3
    ]

  import Phoenix.ConnTest, only: [get: 2]
  import Phoenix.LiveView, only: [send_update: 3]

  alias BB.LiveView.Components.Cameras

  defmodule OnlyHost do
    @moduledoc false
    use Phoenix.LiveView

    @impl Phoenix.LiveView
    def mount(_params, %{"only" => only}, socket), do: {:ok, assign(socket, :only, only)}

    @impl Phoenix.LiveView
    def handle_info({BB.LiveView.Panel, :watch, _id, _target, _watch}, socket),
      do: {:noreply, socket}

    @impl Phoenix.LiveView
    def render(assigns) do
      ~H"""
      <.live_component
        module={Cameras}
        id="camera"
        title="Camera"
        robot_module={BB.LiveView.CameraRobot}
        only={@only}
      />
      """
    end
  end

  describe "discovery" do
    test "lists the robot's cameras without being told about them", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has("[data-role=camera][data-camera=eye]")
      |> assert_has(".bb-camera-label", text: "Eye (link Head)")
      |> assert_has(".bb-camera-stream", text: "160 × 120 · 10.0 fps")
    end

    @tag cameras: [
           %{robot: BB.LiveView.CameraRobot, name: :eye},
           %{robot: BB.LiveView.CameraRobot, name: :gripper_cam, attached_to: {:joint, :wrist}}
         ]
    test "lists every camera on the robot", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> click_button("[data-role=camera-view-toggle]", "Compare all")
      |> assert_has("[data-role=camera]", count: 2)
      |> assert_has(".bb-camera-label", text: "Gripper cam (joint Wrist)")
    end

    test "renders nothing about the driver's options", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> refute_has("*", text: "/dev/video0")
      |> refute_has("*", text: "hunter2")
    end

    test "a robot with no cameras shows only the 3D view", %{conn: conn} do
      conn
      |> visit("/robot")
      |> refute_has("[role=tablist]")
      |> assert_has(".bb-visualisation")
    end
  end

  describe "with no camera package installed" do
    @describetag available?: false

    test "the dashboard hides camera tabs without a camera package", %{conn: conn} do
      conn
      |> visit("/camera_robot")
      |> refute_has("[role=tablist]")
      |> assert_has(".bb-visualisation")
    end

    test "a dashboard with no cameras is otherwise unchanged", %{conn: conn} do
      conn
      |> visit("/robot")
      |> refute_has("[data-role=panel][data-panel=operate-camera]")
      |> assert_has("[data-role=panel][data-panel=operate-commands]")
      |> assert_has("[data-role=panel][data-panel=operate-joints]")
    end
  end

  describe "the visual area tabs" do
    test "start on the 3D view, with no camera asked for anything", %{conn: conn} do
      conn
      |> visit("/camera_robot")
      |> assert_has("[role=tab][aria-selected=true]", text: "3D view")
      |> assert_has("#bb-view-panel-operate-visualisation .bb-visualisation")
      |> refute_has("[data-role=camera]")
      |> refute_has("[data-role=camera-preview]")

      refute_received {:synthetic_camera, {:watching, _camera, _stream, _opts}}
    end

    test "swap which one is on screen", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has("[role=tab][aria-selected=true]", text: "Camera")
      |> assert_has("[data-role=camera]")
      |> refute_has("#bb-view-panel-operate-visualisation .bb-visualisation")
      |> click_button("[data-role=view-tab][data-panel=operate-visualisation]", "3D view")
      |> assert_has("#bb-view-panel-operate-visualisation .bb-visualisation")
      |> refute_has("[data-role=camera]")
    end

    test "leave the side panels alone", %{conn: conn} do
      session = open_cameras(conn, "/camera_robot")

      Enum.each(["operate-commands", "operate-joints"], fn panel ->
        assert_has(session, "[data-role=panel][data-panel=#{panel}]")
      end)
    end

    test "are described for a screen reader", %{conn: conn} do
      conn
      |> visit("/camera_robot")
      |> assert_has("[role=tablist]")
      |> assert_has(
        "#bb-view-tab-operate-camera[role=tab][aria-controls=bb-view-panel-operate-camera]"
      )
      |> assert_has(
        "#bb-view-panel-operate-camera[role=tabpanel][aria-labelledby=bb-view-tab-operate-camera]"
      )
    end

    test "are all reachable from the keyboard", %{conn: conn} do
      # No roving tabindex: without arrow-key handlers it would take the
      # inactive tab out of the tab order and leave it reachable by nothing.
      conn
      |> visit("/camera_robot")
      |> refute_has("[role=tab][tabindex]")
    end
  end

  describe "leaving a camera behind" do
    test "drops the preview, and doesn't start it again on the way back", %{conn: conn} do
      session =
        conn
        |> open_cameras("/camera_robot")
        |> click_button("[data-role=camera-toggle]", "Start capturing")
        |> assert_has("[data-role=camera-preview]")
        |> click_button("[data-role=view-tab][data-panel=operate-visualisation]", "3D view")
        |> click_button("[data-role=view-tab][data-panel=operate-camera]", "Camera")

      # Coming back to the tab must not reopen the connection: that would
      # restart a capture the viewer only asked for once, and left.
      session
      |> refute_has("[data-role=camera-preview]")
      |> assert_has("[data-role=camera-toggle]", text: "Start capturing")
    end

    test "keeps a pause, which is a decision rather than an accident", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> click_button("[data-role=camera-toggle]", "Start capturing")
      |> click_button("[data-role=camera-toggle]", "Pause")
      |> click_button("[data-role=view-tab][data-panel=operate-visualisation]", "3D view")
      |> click_button("[data-role=view-tab][data-panel=operate-camera]", "Camera")
      |> assert_has("[data-role=camera-placeholder]", text: "Paused")
      |> assert_has("[data-role=camera-toggle]", text: "Resume")
    end

    @tag cameras: [%{robot: BB.LiveView.CameraRobot, name: :eye, status: :capturing}]
    test "shows a camera that is still capturing when you return", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has("[data-role=camera-preview]")
      |> click_button("[data-role=view-tab][data-panel=operate-visualisation]", "3D view")
      |> click_button("[data-role=view-tab][data-panel=operate-camera]", "Camera")
      |> assert_has("[data-role=camera-preview]")
    end
  end

  describe "the camera picker" do
    @tag cameras: [
           %{robot: BB.LiveView.CameraRobot, name: :eye},
           %{robot: BB.LiveView.CameraRobot, name: :gripper_cam}
         ]
    test "names every camera, and marks the one on screen", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has("[data-role=camera-choice]", count: 2)
      |> assert_has("[data-role=camera-choice][aria-pressed=true]", text: "eye")
      |> click_button("[data-role=camera-choice][data-camera=gripper_cam]", "gripper_cam")
      |> assert_has("[data-role=camera-choice][aria-pressed=true]", text: "gripper_cam")
    end

    @tag cameras: [
           %{robot: BB.LiveView.CameraRobot, name: :eye},
           %{robot: BB.LiveView.CameraRobot, name: :gripper_cam}
         ]
    test "is put away while comparing them all", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> click_button("[data-role=camera-view-toggle]", "Compare all")
      |> refute_has("[data-role=camera-picker]")
      |> assert_has(".bb-panel-subtitle", text: "All 2 cameras")
    end

    test "offers nothing to compare a single camera with", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> refute_has("[data-role=camera-view-toggle]")
    end
  end

  describe "a panel showing only one camera" do
    @describetag cameras: [
                   %{robot: BB.LiveView.CameraRobot, name: :eye},
                   %{robot: BB.LiveView.CameraRobot, name: :gripper_cam, status: :capturing}
                 ]

    test "shows that camera alone, with no picker and no grid", %{conn: conn} do
      view = live_only(conn, :gripper_cam)

      assert has_element?(view, "[data-role=camera][data-camera=gripper_cam]")
      refute has_element?(view, "[data-role=camera][data-camera=eye]")
      refute has_element?(view, "[data-role=camera-picker]")
      refute has_element?(view, "[data-role=camera-view-toggle]")
    end

    test "watches only that camera", %{conn: conn} do
      _view = live_only(conn, :gripper_cam)

      assert_received {:synthetic_camera, {:watching, :gripper_cam, _stream, _opts}}
      refute_received {:synthetic_camera, {:watching, :eye, _stream, _opts}}
    end

    test "says so when the robot has no such camera", %{conn: conn} do
      view = live_only(conn, :tail)

      assert view
             |> element("[data-role=cameras-empty]")
             |> render() =~ "no camera called :tail"
    end
  end

  describe "the camera selector" do
    @tag cameras: [
           %{robot: BB.LiveView.CameraRobot, name: :eye},
           %{robot: BB.LiveView.CameraRobot, name: :gripper_cam}
         ]
    test "shows one camera at a time", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has("[data-role=camera]", count: 1)
      |> assert_has("[data-role=camera][data-camera=eye]")
      |> refute_has("[data-role=camera][data-camera=gripper_cam]")
    end

    @tag cameras: [
           %{robot: BB.LiveView.CameraRobot, name: :eye},
           %{robot: BB.LiveView.CameraRobot, name: :gripper_cam}
         ]
    test "swapping camera takes the previous preview off screen", %{conn: conn} do
      session =
        conn
        |> open_cameras("/camera_robot")
        |> click_button("[data-role=camera-toggle]", "Start capturing")
        |> assert_has("[data-camera=eye] [data-role=camera-preview]")
        |> click_button("[data-role=camera-choice][data-camera=gripper_cam]", "gripper_cam")

      session
      |> refute_has("[data-role=camera][data-camera=eye]")
      |> assert_has("[data-role=camera-toggle][data-camera=gripper_cam]",
        text: "Start capturing"
      )
      |> click_button("[data-role=camera-choice][data-camera=eye]", "eye")
      |> assert_has("[data-role=camera-toggle][data-camera=eye]", text: "Start capturing")
      |> refute_has("[data-role=camera-preview]")
    end

    @tag cameras: [
           %{robot: BB.LiveView.CameraRobot, name: :eye},
           %{robot: BB.LiveView.CameraRobot, name: :gripper_cam}
         ]
    test "the grid shows them all, and one at a time again afterwards", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> click_button("[data-role=camera-view-toggle]", "Compare all")
      |> assert_has("[data-role=camera]", count: 2)
      |> click_button("[data-role=camera-view-toggle]", "Show one")
      |> assert_has("[data-role=camera]", count: 1)
    end
  end

  describe "an idle camera" do
    test "is not previewed, and nothing is asked of it", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has("[data-camera=eye][data-status=running]")
      |> refute_has("[data-role=camera-preview]")
      |> assert_has("[data-role=camera-placeholder]", text: "Idle — nothing is capturing")
      |> assert_has("[data-role=camera-toggle]", text: "Start capturing")

      # Nothing was watched, so the camera was never asked to capture.
      # Opening a dashboard must not switch every camera on.
      refute_received {:synthetic_camera, {:watching, _camera, _stream, _opts}}
    end

    test "previews once the viewer asks for it", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> click_button("[data-role=camera-toggle]", "Start capturing")
      |> assert_has("[data-role=camera-preview]")
      |> assert_has("[data-role=camera-toggle]", text: "Pause")

      assert_received {:synthetic_camera, {:watching, :eye, _stream, _opts}}
    end

    test "stays shown while the camera is still catching up", %{conn: conn} do
      # Watching is what creates the demand, so the preview has to appear
      # before the camera reports capturing — otherwise nothing would ever
      # start.
      conn
      |> open_cameras("/camera_robot")
      |> click_button("[data-role=camera-toggle]", "Start capturing")
      |> assert_has("[data-camera=eye][data-status=running] [data-role=camera-preview]")
    end
  end

  describe "a camera that is already capturing" do
    @tag cameras: [%{robot: BB.LiveView.CameraRobot, name: :eye, status: :capturing}]
    test "previews without being asked", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has("[data-role=camera-preview]")
      |> assert_has("[data-role=camera-toggle]", text: "Pause")
    end

    @tag cameras: [%{robot: BB.LiveView.CameraRobot, name: :eye, status: :capturing}]
    test "stays hidden if the viewer paused it", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> click_button("[data-role=camera-toggle]", "Pause")
      |> refute_has("[data-role=camera-preview]")
      |> assert_has("[data-role=camera-placeholder]", text: "Paused")
    end
  end

  describe "when the robot says a camera started capturing" do
    test "it appears, without anyone on this page asking", %{conn: conn} do
      session = open_cameras(conn, "/camera_robot")

      refute_has(session, "[data-role=camera-preview]")

      session
      |> capture_started(:eye)
      |> assert_has("[data-role=camera-preview]")
    end

    test "a paused camera stays paused", %{conn: conn} do
      session =
        conn
        |> open_cameras("/camera_robot")
        |> click_button("[data-role=camera-toggle]", "Start capturing")
        |> click_button("[data-role=camera-toggle]", "Pause")

      session
      |> capture_started(:eye)
      |> refute_has("[data-role=camera-preview]")
      |> assert_has("[data-role=camera-placeholder]", text: "Paused")
    end

    test "a camera the viewer started stays shown", %{conn: conn} do
      session =
        conn
        |> open_cameras("/camera_robot")
        |> click_button("[data-role=camera-toggle]", "Start capturing")

      session
      |> capture_started(:eye)
      |> assert_has("[data-role=camera-preview]")
    end
  end

  describe "cameras are independent" do
    @tag cameras: [
           %{robot: BB.LiveView.CameraRobot, name: :eye},
           %{robot: BB.LiveView.CameraRobot, name: :gripper_cam}
         ]
    test "starting one leaves the other alone", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> click_button("[data-role=camera-view-toggle]", "Compare all")
      |> click_button("[data-role=camera-toggle][data-camera=eye]", "Start capturing")
      |> assert_has("[data-camera=eye] [data-role=camera-preview]")
      |> refute_has("[data-camera=gripper_cam] [data-role=camera-preview]")
      |> assert_has("[data-role=camera-toggle][data-camera=gripper_cam]",
        text: "Start capturing"
      )
    end
  end

  describe "previews" do
    @tag cameras: [%{robot: BB.LiveView.CameraRobot, name: :eye, status: :capturing}]
    test "play over WebRTC in the CameraPlayer hook", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has(
        "video#bb-camera-video-eye-1[data-role=camera-preview][phx-hook=CameraPlayer]"
      )
      |> assert_has("[data-role=camera-preview][data-camera=eye][data-session='1']")
    end

    @tag cameras: [%{robot: BB.LiveView.CameraRobot, name: :eye, status: :capturing}]
    test "hand the browser the dashboard's ICE servers", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has("[data-role=camera-preview][data-ice-servers*='turn:turn.example.com:3478']")

      assert_received {:synthetic_camera, {:watching, :eye, _stream, opts}}
      assert opts[:ice_servers] == CameraRobot.ice_servers()
    end

    @tag cameras: [%{robot: BB.LiveView.CameraRobot, name: :eye, status: :declared}]
    test "an offline camera is shown as offline, not hidden", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has("[data-role=camera][data-status=declared]")
      |> assert_has(".bb-camera-status", text: "Offline")
      |> assert_has("[data-role=camera-placeholder]",
        text: "declared in the robot but not running"
      )
      |> refute_has("[data-role=camera-preview]")
    end

    @tag cameras: [
           %{
             robot: BB.LiveView.CameraRobot,
             name: :depth,
             stream: %{format: {:raw, :Y16}, width: 64, height: 48, frame_rate: nil}
           }
         ]
    test "a camera the browser can't be sent says why", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has("[data-role=camera-placeholder]", text: "only raw :I420 streams can")
      |> refute_has("[data-role=camera-preview]")
      |> refute_has("[data-role=camera-toggle]")
    end

    @tag cameras: [%{robot: BB.LiveView.CameraRobot, name: :eye, stream: nil}]
    test "a camera that hasn't reported a format yet waits rather than failing", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has(".bb-camera-stream", text: "Format unknown")
      |> assert_has("[data-role=camera-placeholder]", text: "Waiting for the driver")
    end

    @tag cameras: [
           %{robot: BB.LiveView.CameraRobot, name: :eye, status: :capturing},
           %{robot: BB.LiveView.CameraRobot, name: :gripper_cam, status: :capturing}
         ]
    test "pausing one camera leaves the other's stream alone", %{conn: conn} do
      # Resuming starts a new session for the resumed camera only. Every other
      # camera's element must stay exactly as it was, or reviving one preview
      # tears down and rebuilds all of them.
      conn
      |> open_cameras("/camera_robot")
      |> click_button("[data-role=camera-view-toggle]", "Compare all")
      |> assert_has("#bb-camera-video-gripper_cam-1")
      |> click_button("[data-role=camera-toggle][data-camera=eye]", "Pause")
      |> click_button("[data-role=camera-toggle][data-camera=eye]", "Resume")
      |> assert_has("#bb-camera-video-gripper_cam-1")
      |> assert_has("#bb-camera-video-eye-2")
    end

    @tag cameras: [%{robot: BB.LiveView.CameraRobot, name: :eye, status: :capturing}]
    test "pausing drops the video and stops the stream", %{conn: conn} do
      session = open_cameras(conn, "/camera_robot")
      assert_received {:synthetic_camera, {:watching, :eye, stream, _opts}}

      session
      |> click_button("[data-role=camera-toggle]", "Pause")
      |> refute_has("[data-role=camera-preview]")
      |> assert_has("[data-role=camera-placeholder]", text: "Paused")

      assert_received {:synthetic_camera, {:unwatched, :eye, ^stream}}

      session
      |> click_button("[data-role=camera-toggle]", "Resume")
      |> assert_has("[data-role=camera-preview]")

      assert_received {:synthetic_camera, {:watching, :eye, _stream, _opts}}
    end
  end

  describe "without bb_camera_webrtc" do
    @describetag webrtc?: false

    test "the camera is listed, and the tab says how to preview it", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> assert_has("[data-role=camera][data-camera=eye]")
      |> assert_has("[data-role=camera-placeholder]", text: "Previews need bb_camera_webrtc")
      |> refute_has("[data-role=camera-toggle]")
      |> refute_has("[data-role=camera-preview]")
    end

    @tag cameras: [%{robot: BB.LiveView.CameraRobot, name: :eye, status: :capturing}]
    test "even a capturing camera isn't watched", %{conn: conn} do
      conn
      |> open_cameras("/camera_robot")
      |> refute_has("[data-role=camera-preview]")

      refute_received {:synthetic_camera, {:watching, _camera, _stream, _opts}}
    end
  end

  describe "streaming" do
    @describetag cameras: [%{robot: BB.LiveView.CameraRobot, name: :eye, status: :capturing}]

    @offer %{"type" => "sdp_offer", "data" => %{"type" => "offer", "sdp" => "v=0"}}
    @answer %{"type" => "sdp_answer", "data" => %{"type" => "answer", "sdp" => "v=0"}}

    test "a visible camera is watched once", %{conn: conn} do
      _view = live_cameras(conn)

      assert_received {:synthetic_camera, {:watching, :eye, _stream, _opts}}
      refute_received {:synthetic_camera, {:watching, _camera, _stream, _opts}}
    end

    test "the camera's signalling reaches the browser", %{conn: conn} do
      view = live_cameras(conn)
      assert_received {:synthetic_camera, {:watching, :eye, stream, _opts}}

      SyntheticCamera.to_browser(stream, @offer)

      assert_push_event(view, "webrtc_signaling-bb-camera-video-eye-1", @offer)
    end

    test "the browser's signalling reaches the camera", %{conn: conn} do
      view = live_cameras(conn)

      view
      |> element("#bb-camera-video-eye-1")
      |> render_hook("webrtc_signaling", Map.merge(@answer, %{"camera" => "eye", "session" => 1}))

      assert_received {:synthetic_camera, {:from_browser, :eye, @answer}}
    end

    test "signalling from a session that has ended is dropped", %{conn: conn} do
      view = live_cameras(conn)
      candidate = %{"type" => "ice_candidate", "data" => %{"candidate" => "candidate:1"}}

      view
      |> element("#bb-camera-video-eye-1")
      |> render_hook("webrtc_signaling", Map.merge(@answer, %{"camera" => "eye", "session" => 0}))

      refute_received {:synthetic_camera, {:from_browser, :eye, _message}}

      view
      |> element("#bb-camera-video-eye-1")
      |> render_hook(
        "webrtc_signaling",
        Map.merge(candidate, %{"camera" => "eye", "session" => 1})
      )

      assert_received {:synthetic_camera, {:from_browser, :eye, ^candidate}}
    end

    test "a stream that ends is watched again at once, in a new session", %{conn: conn} do
      view = live_cameras(conn)
      assert_received {:synthetic_camera, {:watching, :eye, stream, _opts}}
      SyntheticCamera.to_browser(stream, @offer)
      assert_push_event(view, "webrtc_signaling-bb-camera-video-eye-1", @offer)

      SyntheticCamera.end_stream(stream)

      assert render(view) =~ "bb-camera-video-eye-2"
      assert_received {:synthetic_camera, {:watching, :eye, again, _opts}}
      SyntheticCamera.to_browser(again, @offer)
      assert_push_event(view, "webrtc_signaling-bb-camera-video-eye-2", @offer)

      assert has_element?(view, "#bb-camera-video-eye-2")
      refute has_element?(view, "#bb-camera-video-eye-1")
    end

    test "a stream that ends before it says anything is retried later", %{conn: conn} do
      view = live_cameras(conn)
      assert_received {:synthetic_camera, {:watching, :eye, stream, _opts}}

      SyntheticCamera.end_stream(stream)

      assert render(view) =~ "trying again shortly"
      refute has_element?(view, "[data-role=camera-preview]")
      refute_received {:synthetic_camera, {:watching, _camera, _stream, _opts}}

      send_update(view.pid, Cameras, id: "operate-camera", event: {:retry, "eye", 1})

      assert_receive {:synthetic_camera, {:watching, :eye, _again, _opts}}
      assert has_element?(view, "#bb-camera-video-eye-2")
    end

    test "a retry that is no longer wanted does nothing", %{conn: conn} do
      view = live_cameras(conn)
      assert_received {:synthetic_camera, {:watching, :eye, stream, _opts}}
      SyntheticCamera.end_stream(stream)

      view |> element("[data-role=camera-toggle]") |> render_click()
      send_update(view.pid, Cameras, id: "operate-camera", event: {:retry, "eye", 1})

      assert render(view) =~ "Paused"
      refute_received {:synthetic_camera, {:watching, _camera, _stream, _opts}}
    end

    test "switching to the 3D view stops watching", %{conn: conn} do
      view = live_cameras(conn)
      assert_received {:synthetic_camera, {:watching, :eye, stream, _opts}}

      view |> element("[data-role=view-tab][data-panel=operate-visualisation]") |> render_click()

      assert_received {:synthetic_camera, {:unwatched, :eye, ^stream}}
    end

    @tag cameras: [
           %{robot: BB.LiveView.CameraRobot, name: :eye, status: :capturing},
           %{robot: BB.LiveView.CameraRobot, name: :gripper_cam, status: :capturing}
         ]
    test "choosing another camera stops watching the first", %{conn: conn} do
      view = live_cameras(conn)
      assert_received {:synthetic_camera, {:watching, :eye, stream, _opts}}

      view |> element("[data-role=camera-choice][data-camera=gripper_cam]") |> render_click()

      assert_received {:synthetic_camera, {:unwatched, :eye, ^stream}}
      assert_received {:synthetic_camera, {:watching, :gripper_cam, _stream, _opts}}
    end
  end

  # Every camera assertion needs the Cameras tab open: the 3D view is the
  # default, and the camera panel renders nothing — no `<video>`, no stream —
  # until it is the chosen one.
  defp open_cameras(conn, path) do
    conn
    |> visit(path)
    |> click_button("[data-role=view-tab][data-panel=operate-camera]", "Camera")
  end

  # The same, driven through `Phoenix.LiveViewTest` for the tests that need
  # the view itself: its pushed events and its hook events.
  defp live_cameras(conn) do
    {:ok, view, _html} = live(conn, "/camera_robot")
    view |> element("[data-role=view-tab][data-panel=operate-camera]") |> render_click()
    view
  end

  # The dashboard has no route for a robot whose screens name a camera, so a
  # panel limited to one is hosted on its own.
  defp live_only(conn, camera) do
    {:ok, view, _html} = live_isolated(conn, OnlyHost, session: %{"only" => camera})
    view
  end

  # The dashboard forwards a camera's lifecycle events to this component, which
  # re-reads the camera list. Flipping the hub's status and handing the
  # LiveView the message the robot would have published takes the same path,
  # with no browser and no waiting.
  defp capture_started(session, camera) do
    :ok = SyntheticCamera.set_status(camera, :capturing)

    message = %BB.Message{
      frame_id: camera,
      robot: BB.LiveView.CameraRobot,
      monotonic_time: System.monotonic_time(),
      wall_time: System.system_time(:nanosecond),
      node: node(),
      payload: %BB.Message.Camera.BeginCapture{subscriber_count: 1}
    }

    PhoenixTest.unwrap(session, fn view ->
      send(view.pid, {:bb, [:sensor, :head, camera], message})
      Phoenix.LiveViewTest.render(view)
    end)
  end
end
