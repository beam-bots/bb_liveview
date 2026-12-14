# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Panel do
  @moduledoc """
  Write a dashboard panel of your own.

  A panel is a `Phoenix.LiveComponent` that does `use BB.LiveView.Panel`.
  Put it on a screen with `panel MyPanel` or `panel {MyPanel, opts}`; the
  options become its assigns, alongside `id`, `title` and `robot_module`.

      defmodule MyAppWeb.BatteryPanel do
        use BB.LiveView.Panel

        @impl BB.LiveView.Panel
        def options_schema, do: BB.LiveView.Panel.sensor_options()

        @impl Phoenix.LiveComponent
        def render(assigns) do
          ~H\"\"\"
          <div>
            <.panel title={@title} message={@message}>
              <:cell :let={battery}>
                <.value value={Localize.Unit.new!(battery.voltage, "volt")} />
              </:cell>
            </.panel>
          </div>
          \"\"\"
        end
      end

      # in the robot
      panel {MyAppWeb.BatteryPanel, sensor: :battery}, title: "Battery"

  The `<div>` is there because a LiveComponent's root must be a plain HTML
  tag, not a component.

  ## Messages

  A panel names the topics it watches by returning them from `topics/1`. By
  default that is the `path` option, if it has one, or the topic of the
  sensor named by its `sensor` option. The dashboard hands it the newest
  message on each of them at most `refresh_rate` times a second (default
  5 hertz), however fast they are published: `@message` is the newest of
  all, and `@messages` the newest on each topic, keyed by path. Both are
  `BB.Message`s; `@message` is `nil` until the first arrives.

  Only what the dashboard subscribes to can be watched: topics beneath
  `[:sensor]`, `[:param]`, `[:command]` and `[:state_machine]`.

  A panel that needs to do more with its messages defines its own `update/2`
  and calls `update/3` from it for everything it doesn't handle itself.

  ## Building blocks

  `use BB.LiveView.Panel` imports `BB.LiveView.Components`: `panel/1`, the
  frame every dashboard panel is drawn in, and the pieces that go in it,
  such as `value/1` and `sparkline/1`.
  """

  import BB.Unit
  import BB.Unit.Option

  alias BB.Robot.Units

  @typedoc "A PubSub path, such as `[:sensor, :base_link, :imu]`."
  @type topic :: [atom()]

  @doc """
  The options the panel takes. Compiling the robot fails if it gives the
  panel others, or values of the wrong type, when the panel can be loaded by
  then. Otherwise the options are checked when the panel is shown, and the
  panel says what's wrong. See "When the options are checked" in How to
  Write Your Own Panel.
  """
  @callback options_schema() :: Spark.Options.schema()

  @doc "The topics to watch, given the panel's assigns."
  @callback topics(assigns :: map()) :: [topic()]

  @optional_callbacks options_schema: 0, topics: 1

  @default_refresh_rate ~u(5 hertz)

  defmacro __using__(_opts) do
    quote do
      use Phoenix.LiveComponent

      import BB.LiveView.Components

      @behaviour unquote(__MODULE__)

      @impl Phoenix.LiveComponent
      def update(assigns, socket), do: unquote(__MODULE__).update(__MODULE__, assigns, socket)

      defoverridable update: 2
    end
  end

  @doc """
  The options of a panel that shows one sensor: the `sensor` to watch and the
  `refresh_rate`. Add a panel's own options to them.
  """
  @spec sensor_options() :: Spark.Options.schema()
  def sensor_options do
    [
      sensor: [type: :atom, required: true, doc: "The sensor whose messages to show."],
      refresh_rate: refresh_rate_option()
    ]
  end

  @doc "A `window` option, for a panel with sparklines."
  @spec window_option() :: keyword()
  def window_option do
    [type: :pos_integer, default: 60, doc: "How many seconds of history its sparklines show."]
  end

  @doc "The `refresh_rate` option, for a panel's `options_schema/0`."
  @spec refresh_rate_option() :: keyword()
  def refresh_rate_option do
    [
      type: {:custom, __MODULE__, :validate_refresh_rate, []},
      default: @default_refresh_rate,
      doc: "How often, at most, the panel shows a new message. Above zero, in any frequency unit."
    ]
  end

  @doc false
  @spec validate_refresh_rate(term()) :: {:ok, Localize.Unit.t()} | {:error, String.t()}
  def validate_refresh_rate(rate) do
    {:custom, option, function, [options]} = unit_type(compatible: :hertz)

    with {:ok, rate} <- apply(option, function, [rate, options]) do
      if hertz(rate) > 0,
        do: {:ok, rate},
        else: {:error, "a refresh rate must be above zero, got #{inspect(rate)}"}
    end
  end

  @doc """
  The `update/2` that `use BB.LiveView.Panel` defines, for a panel that
  defines its own to fall back on.
  """
  @spec update(module(), map(), Phoenix.LiveView.Socket.t()) ::
          {:ok, Phoenix.LiveView.Socket.t()}
  def update(_module, %{event: {:messages, messages}}, socket) do
    {:ok, put_messages(socket, messages)}
  end

  def update(module, assigns, socket) do
    socket =
      socket
      |> Phoenix.Component.assign(assigns)
      |> Phoenix.Component.assign_new(:message, fn -> nil end)
      |> Phoenix.Component.assign_new(:messages, fn -> %{} end)

    topics =
      if function_exported?(module, :topics, 1),
        do: module.topics(socket.assigns),
        else: default_topics(socket.assigns)

    {:ok, watch(socket, topics, socket.assigns[:refresh_rate] || @default_refresh_rate)}
  end

  @doc """
  Tells the dashboard which topics this panel watches, and how often to hand
  it their messages: at most `refresh_rate` times a second, or each one as
  it arrives when `nil`. They arrive as an `{:messages, [{path, message}]}`
  event, oldest first.

  Call it whenever the panel is updated, not only when its topics change:
  the dashboard forgets a panel's watch when the panel leaves the screen,
  and LiveView may bring the panel back with its old assigns rather than
  mounting it again. The dashboard ignores a watch it already has.
  """
  @spec watch(Phoenix.LiveView.Socket.t(), [topic()], Localize.Unit.t() | nil) ::
          Phoenix.LiveView.Socket.t()
  def watch(socket, topics, refresh_rate) do
    send(
      self(),
      {__MODULE__, :watch, socket.assigns.id, socket.assigns.myself,
       {topics, interval_ms(refresh_rate)}}
    )

    socket
  end

  @doc """
  The topic a robot's sensor publishes on: `[:sensor | path]`, where `path`
  runs from the root link to the sensor, or is just its name for one in the
  robot's `sensors` section.
  """
  @spec sensor_topic(module(), atom()) :: topic()
  def sensor_topic(robot_module, sensor) do
    robot = robot_module.robot()

    parents =
      case robot.sensors do
        %{^sensor => %{attached_to: {_kind, name}}} -> robot |> BB.Robot.path_to(name) |> elem(1)
        _robot_sensors -> []
      end

    [:sensor | parents ++ [sensor]]
  end

  defp default_topics(%{path: path}) when is_list(path), do: [path]

  defp default_topics(%{sensor: sensor, robot_module: robot_module}) when is_atom(sensor),
    do: [sensor_topic(robot_module, sensor)]

  defp default_topics(_assigns), do: []

  defp interval_ms(nil), do: nil

  defp interval_ms(rate), do: max(round(1000 / hertz(rate)), 1)

  defp hertz(rate), do: rate |> Localize.Unit.convert!("hertz") |> Units.extract_float()

  defp put_messages(socket, messages) do
    by_topic = Map.merge(socket.assigns.messages, Map.new(messages))
    {_path, newest} = List.last(messages)

    Phoenix.Component.assign(socket, message: newest, messages: by_topic)
  end
end
