# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.AnnotatedRobot do
  @moduledoc false

  # A real robot with nothing on it, for publishing annotations through
  # `BB.PubSub` to a dashboard whose cameras come from
  # `BB.LiveView.SyntheticCamera`. Publishing to a path needs a running robot's
  # registry, not a sensor at the end of it.

  use BB

  settings do
    name(:bb_liveview_annotated_robot)
  end

  topology do
    link :head do
    end
  end
end

defmodule BB.LiveView.Sighting do
  @moduledoc false

  # A payload that draws itself over a camera's video: a circle at `at`, or
  # nothing when `at` is `nil`, which clears the layer. `lifetime` is a field
  # only so the tests can choose it; a real payload fixes it.

  import BB.Unit

  defstruct [:at, lifetime: ~u(60 second)]

  use BB.Message,
    schema: [
      at: [type: :any, default: nil, doc: "Where it was seen, or nil"],
      lifetime: [type: :any, default: ~u(60 second), doc: "How long it is drawn for"]
    ]

  @type t :: %__MODULE__{at: {number, number} | nil, lifetime: Localize.Unit.t() | :infinity}

  defimpl BB.Camera.Annotation do
    alias BB.Camera.Annotation.{Circle, Layer}

    @red %{red: 1.0, green: 0.0, blue: 0.0, alpha: 1.0}

    def layer(%{at: at, lifetime: lifetime}) do
      Layer.new!(width: 320, height: 240, lifetime: lifetime, primitives: circles(at))
    end

    defp circles(nil), do: []

    defp circles(at),
      do: [Circle.new!(position: at, diameter: 8, fill_color: @red)]
  end
end
