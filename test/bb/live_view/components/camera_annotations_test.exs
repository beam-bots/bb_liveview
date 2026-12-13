# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.CameraAnnotationsTest do
  # The robot's registry is global.
  use BB.LiveView.CameraCase, async: false

  use Mimic

  import BB.Unit
  import Phoenix.ConnTest, only: [get: 2]

  import Phoenix.LiveViewTest,
    only: [
      assert_push_event: 3,
      element: 2,
      element: 3,
      has_element?: 1,
      has_element?: 2,
      live: 2,
      refute_push_event: 4,
      render: 1,
      render_click: 1
    ]

  alias BB.LiveView.AnnotatedRobot
  alias BB.LiveView.Components.Cameras
  alias BB.LiveView.Sighting
  alias BB.LiveView.TwoCameraRobot

  @moduletag cameras: [
               %{
                 robot: AnnotatedRobot,
                 name: :eye,
                 path: [:sensor, :head, :eye],
                 status: :capturing
               }
             ]

  @event "annotation-bb-camera-video-eye-1"
  @markers [:sensor, :head, :eye, :markers]
  @layer "sensor/head/eye/markers"

  setup do
    start_supervised!(AnnotatedRobot)
    :ok
  end

  describe "a drawable message beneath a watched camera" do
    test "is pushed to the camera's player as a layer", %{conn: conn} do
      view = live_cameras(conn)

      publish(@markers, at: {10, 20})

      assert_push_event(view, @event, %{
        layer: @layer,
        width: 320,
        height: 240,
        primitives: [%{"kind" => "circle", "position" => [10, 20], "diameter" => 8}]
      })
    end

    test "replaces the layer whole, each time", %{conn: conn} do
      view = live_cameras(conn)

      publish(@markers, at: {10, 20})
      assert_push_event(view, @event, %{layer: @layer, primitives: [_one]})

      publish(@markers, at: {30, 40})
      assert_push_event(view, @event, %{layer: @layer, primitives: [%{"position" => [30, 40]}]})
    end

    test "with nothing to draw clears the layer", %{conn: conn} do
      view = live_cameras(conn)

      publish(@markers, at: nil)

      assert_push_event(view, @event, %{layer: @layer, primitives: []})
    end

    test "is labelled after the estimator that published it", %{conn: conn} do
      view = live_cameras(conn)

      publish(@markers, at: {1, 1})

      assert_push_event(view, @event, %{layer: @layer, label: "markers"})
    end

    test "is drawn over the video, in an overlay the server leaves alone", %{conn: conn} do
      view = live_cameras(conn)

      assert has_element?(
               view,
               ".bb-camera-stage #bb-camera-video-eye-1-overlay[data-role=camera-overlay][phx-update=ignore]"
             )
    end

    test "is toggled from a list the browser fills, not the server", %{conn: conn} do
      view = live_cameras(conn)

      publish(@markers, at: {1, 1})
      assert_push_event(view, @event, %{layer: @layer})

      assert has_element?(
               view,
               "#bb-camera-video-eye-1-layers[data-role=camera-layers][phx-update=ignore]"
             )

      refute has_element?(view, "[data-role=annotation-toggle]")
    end

    test "is one layer per publishing path", %{conn: conn} do
      view = live_cameras(conn)

      publish(@markers, at: nil)
      publish([:sensor, :head, :eye, :faces], at: nil)

      assert_push_event(view, @event, %{layer: @layer, label: "markers"})
      assert_push_event(view, @event, %{layer: "sensor/head/eye/faces", label: "faces"})
    end
  end

  describe "what reaches the Cameras component" do
    @describetag cameras: [
                   %{
                     robot: AnnotatedRobot,
                     name: :eye,
                     path: [:sensor, :head, :eye],
                     status: :capturing
                   },
                   %{
                     robot: AnnotatedRobot,
                     name: :tail,
                     path: [:sensor, :tail],
                     status: :capturing
                   }
                 ]

    setup do
      test = self()

      stub(Cameras, :update, fn
        %{event: {:messages, messages}} = assigns, socket ->
          for {path, _message} <- messages, do: send(test, {:sensor_message_reached, path})
          call_original(Cameras, :update, [assigns, socket])

        assigns, socket ->
          call_original(Cameras, :update, [assigns, socket])
      end)

      :ok
    end

    test "is only what is published on or beneath a watched camera", %{conn: conn} do
      view = live_cameras(conn)
      allow(Cameras, self(), view.pid)

      publish([:sensor, :tail, :markers], at: {1, 1})
      publish([:sensor, :elsewhere], at: {1, 1})
      publish([:sensor, :head, :eye], at: {1, 1})
      publish(@markers, at: {1, 1})
      drain(view)

      assert_received {:sensor_message_reached, @markers}
      assert_received {:sensor_message_reached, [:sensor, :head, :eye]}
      refute_received {:sensor_message_reached, [:sensor, :tail, :markers]}
      refute_received {:sensor_message_reached, [:sensor, :elsewhere]}
    end

    test "is nothing once the camera stops being watched", %{conn: conn} do
      view = live_cameras(conn)
      allow(Cameras, self(), view.pid)

      view |> element("[data-role=camera-toggle][data-camera=eye]") |> render_click()
      publish(@markers, at: {1, 1})
      drain(view)

      refute_received {:sensor_message_reached, @markers}
    end
  end

  describe "two camera panels on one screen" do
    @describetag cameras: [
                   %{
                     robot: TwoCameraRobot,
                     name: :eye,
                     path: [:sensor, :base_link, :eye],
                     status: :capturing
                   },
                   %{
                     robot: TwoCameraRobot,
                     name: :tail,
                     path: [:sensor, :base_link, :tail],
                     status: :capturing
                   }
                 ]

    setup do
      start_supervised!(TwoCameraRobot)
      test = self()

      stub(Cameras, :update, fn
        %{event: {:messages, messages}} = assigns, socket ->
          for {path, _message} <- messages,
              do: send(test, {:sensor_message_reached, socket.assigns.id, path})

          call_original(Cameras, :update, [assigns, socket])

        assigns, socket ->
          call_original(Cameras, :update, [assigns, socket])
      end)

      :ok
    end

    test "are titled after their cameras", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/two_camera_robot?screen=watch")

      assert has_element?(element(view, "[data-panel=watch-camera] .bb-panel-title", "Eye"))
      assert has_element?(element(view, "[data-panel=watch-camera-2] .bb-panel-title", "Tail"))
    end

    test "each get the annotations for their own camera", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/two_camera_robot?screen=watch")
      allow(Cameras, self(), view.pid)
      drain(view)

      BB.publish(
        TwoCameraRobot,
        [:sensor, :base_link, :eye, :markers],
        BB.Message.new!(Sighting, :eye, at: {1, 1})
      )

      BB.publish(
        TwoCameraRobot,
        [:sensor, :base_link, :tail, :markers],
        BB.Message.new!(Sighting, :tail, at: {1, 1})
      )

      drain(view)

      assert_received {:sensor_message_reached, "watch-camera",
                       [:sensor, :base_link, :eye, :markers]}

      assert_received {:sensor_message_reached, "watch-camera-2",
                       [:sensor, :base_link, :tail, :markers]}
    end
  end

  describe "a message from another node" do
    test "is dropped, because its capture time is on another node's clock", %{conn: conn} do
      view = live_cameras(conn)

      remote = %{BB.Message.new!(Sighting, :eye, at: {1, 1}) | node: :elsewhere@nohost}
      BB.publish(AnnotatedRobot, @markers, remote)
      publish(@markers, at: {2, 2})

      assert_push_event(view, @event, %{primitives: [%{"position" => [2, 2]}]})
      refute_push_event(view, @event, %{primitives: [%{"position" => [1, 1]}]}, 0)
    end
  end

  describe "a layer's time to live" do
    test "counts from the frame's capture time, not from arrival", %{conn: conn} do
      view = live_cameras(conn)

      captured_at =
        System.monotonic_time(:nanosecond) - System.convert_time_unit(10, :second, :nanosecond)

      publish(@markers, [at: {1, 1}, lifetime: ~u(60 second)], monotonic_time: captured_at)

      assert_push_event(view, @event, %{layer: @layer, ttl: ttl})
      assert ttl > 0 and ttl <= 50_000
    end

    test "has already run out for a message older than its lifetime, which clears the layer",
         %{conn: conn} do
      view = live_cameras(conn)

      captured_at =
        System.monotonic_time(:nanosecond) - System.convert_time_unit(2, :second, :nanosecond)

      publish(@markers, [at: {1, 1}, lifetime: ~u(1 second)], monotonic_time: captured_at)

      assert_push_event(view, @event, %{layer: @layer, ttl: 0, primitives: []})
    end

    test "is nil for a layer that never expires", %{conn: conn} do
      view = live_cameras(conn)

      publish(@markers, at: {1, 1}, lifetime: :infinity)

      assert_push_event(view, @event, %{layer: @layer, ttl: nil, primitives: [_circle]})
    end
  end

  describe "is not drawn" do
    test "a message that can't be drawn", %{conn: conn} do
      view = live_cameras(conn)

      BB.publish(
        AnnotatedRobot,
        [:sensor, :head, :eye, :state],
        BB.Message.new!(BB.Message.Camera.CaptureState, :eye,
          capture_state: :capturing,
          frames: 0,
          measured_frame_rate: nil,
          requested_frame_rate: nil,
          subscriber_count: 1
        )
      )

      publish(@markers, at: nil)

      assert_push_event(view, @event, %{layer: @layer})
      refute_push_event(view, @event, %{layer: "sensor/head/eye/state"}, 0)
    end

    test "the camera's own topic, which is its lifecycle", %{conn: conn} do
      view = live_cameras(conn)

      publish([:sensor, :head, :eye], at: {1, 1})
      publish(@markers, at: nil)

      assert_push_event(view, @event, %{layer: @layer})
      refute_push_event(view, @event, %{layer: "sensor/head/eye"}, 0)
    end

    @tag cameras: [
           %{robot: AnnotatedRobot, name: :eye, path: [:sensor, :head, :eye], status: :running}
         ]
    test "a camera nobody is watching", %{conn: conn} do
      view = live_cameras(conn)
      publish(@markers, at: {1, 1})

      view |> element("[data-role=camera-toggle]") |> render_click()
      publish(@markers, at: {2, 2})

      assert_push_event(view, @event, %{primitives: [%{"position" => [2, 2]}]})
      refute_push_event(view, @event, %{primitives: [%{"position" => [1, 1]}]}, 0)
    end
  end

  defp live_cameras(conn) do
    {:ok, view, _html} = live(conn, "/annotated_robot")
    view |> element("[data-role=view-tab][data-panel=operate-camera]") |> render_click()
    view
  end

  # The dashboard hands a message to a panel with `send_update/3`, which is
  # itself a message to the dashboard, queued behind anything already
  # waiting. A message published before one render is delivered by the
  # dashboard before it, but reaches the panel only after it; a second
  # render waits for that.
  defp drain(view) do
    render(view)
    render(view)
  end

  defp publish(path, attrs, opts \\ []) do
    BB.publish(AnnotatedRobot, path, BB.Message.new!(Sighting, :eye, attrs, opts))
  end
end
