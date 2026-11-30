# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.CameraAnnotationsTest do
  # The robot's registry is global.
  use BB.LiveView.CameraCase, async: false

  import BB.Unit
  import Phoenix.ConnTest, only: [get: 2]

  import Phoenix.LiveViewTest,
    only: [
      assert_push_event: 3,
      element: 2,
      has_element?: 2,
      has_element?: 3,
      live: 2,
      refute_push_event: 4,
      render_click: 1
    ]

  alias BB.LiveView.AnnotatedRobot
  alias BB.LiveView.Sighting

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

    test "gets a toggle named after the estimator that published it", %{conn: conn} do
      view = live_cameras(conn)
      refute has_element?(view, "[data-role=annotation-toggle]")

      publish(@markers, at: nil)
      assert_push_event(view, @event, %{layer: @layer})

      assert has_element?(
               view,
               ~s([data-role=annotation-toggle][data-camera=eye][data-layer="#{@layer}"][aria-pressed=true]),
               "markers"
             )
    end

    test "is drawn over the video, in an overlay the server leaves alone", %{conn: conn} do
      view = live_cameras(conn)

      assert has_element?(
               view,
               ".bb-camera-stage #bb-camera-video-eye-1-overlay[data-role=camera-overlay][phx-update=ignore]"
             )
    end

    test "is one layer per publishing path", %{conn: conn} do
      view = live_cameras(conn)

      publish(@markers, at: nil)
      publish([:sensor, :head, :eye, :faces], at: nil)

      assert_push_event(view, @event, %{layer: @layer})
      assert_push_event(view, @event, %{layer: "sensor/head/eye/faces"})
      assert has_element?(view, "[data-role=annotation-toggle]", "faces")
      assert has_element?(view, "[data-role=annotation-toggle]", "markers")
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
    view |> element("[data-role=view-tab][data-tab=cameras]") |> render_click()
    view
  end

  defp publish(path, attrs, opts \\ []) do
    BB.publish(AnnotatedRobot, path, BB.Message.new!(Sighting, :eye, attrs, opts))
  end
end
