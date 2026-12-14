# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Dashboard do
  @moduledoc """
  Declares the screens of a robot's dashboard.

      defmodule MyRobot do
        use BB, extensions: [BB.LiveView.Dashboard]

        # ... topology, commands, parameters ...

        dashboard do
          screen :operate do
            main do
              visualisation()
              camera :head_camera
            end

            side do
              drive publish: {MyRobot.Drive, :tick}, stop: {MyRobot.Drive, :stop}
              commands [:home, :stow]
              joints()
            end
          end

          screen :monitor do
            layout :grid
            columns 4

            camera :head_camera, span: {2, 2}
            event_stream filter: [:command]
            panel {BB.LiveView.Panel.PowerState, sensor: :battery}
            panel MyAppWeb.WeatherPanel
          end

          screen :tune do
            main do
              parameters [:balance]
            end
          end
        end
      end

  Each `screen` is a tab in the dashboard's status strip, in the order they
  are declared. A screen is either split into a `main` region, whose panels
  share one large view with a tab for each, a `side` region, whose panels
  stack beside it, or both; or, with `layout: :grid`, a grid of `columns`
  columns in which each panel takes `span: {columns, rows}` cells.

  The status strip — safety, running commands — the **Alarms** screen, there
  while Alarmist is running (see `BB.LiveView.Alarms`), and the **Events**
  screen, always the last tab, can't be configured, so every Beam Bots
  dashboard behaves the same in an emergency.

  A robot without a `dashboard` section gets
  `BB.LiveView.Dashboard.default_screens/1`. Declaring any screen replaces
  them all: write out every screen the dashboard should have.

  Compiling the robot fails when a screen can't be drawn as written, or when
  a panel names a joint, command, sensor or parameter group the robot
  doesn't declare. Only the first problem is reported. The section imports
  `BB.Unit`, so options such as a panel's `refresh_rate` can be written
  `~u(2 hertz)`. To write a panel of your own, see `BB.LiveView.Panel`.
  """

  alias BB.LiveView.Dashboard.{Panel, Region, Screen}
  alias Spark.Dsl.Extension

  @span [
    type: {:tuple, [:pos_integer, :pos_integer]},
    default: {1, 1},
    doc: """
    The `{columns, rows}` cells the panel takes on a `:grid` screen, no wider
    than the screen's `columns`. On a narrow window the grid becomes one
    column and only the rows count. A panel in `main` or `side` with any
    other span than `{1, 1}` fails to compile.
    """
  ]

  @title_doc "The panel's heading, which is also its tab's label in `main`."

  @visualisation %Spark.Dsl.Entity{
    name: :visualisation,
    describe: """
    The 3D view of the robot's visuals, posed by its joint positions as they
    arrive.
    """,
    examples: ["visualisation()", "visualisation title: \"Model\""],
    target: Panel,
    auto_set_fields: [type: :visualisation],
    schema: [
      title: [type: :string, doc: ~s(#{@title_doc} "3D view" unless given.)],
      span: @span
    ]
  }

  @camera %Spark.Dsl.Entity{
    name: :camera,
    describe: """
    A live camera preview. Name a camera to show only that one, or leave it
    out to show every camera the robot declares, with a picker. Needs
    `bb_camera` to find cameras and `bb_camera_webrtc` to preview them; the
    panel says which is missing. Compiling the robot fails if the name isn't
    one of its sensors.
    """,
    examples: ["camera :head_camera", "camera()"],
    target: Panel,
    args: [{:optional, :camera}],
    auto_set_fields: [type: :camera],
    schema: [
      camera: [type: :atom, doc: "The camera sensor to show. Every camera when left out."],
      title: [
        type: :string,
        doc: """
        #{@title_doc} "Camera" unless given, or a named camera's name in
        words, such as "Head camera".
        """
      ],
      span: @span
    ]
  }

  @joints %Spark.Dsl.Entity{
    name: :joints,
    describe: """
    A position slider for each movable joint — revolute, continuous or
    prismatic — with its measured position. Compiling the robot fails if a
    listed joint doesn't exist or can't be moved this way.
    """,
    examples: ["joints()", "joints [:shoulder, :elbow]"],
    target: Panel,
    args: [{:optional, :joints, :all}],
    auto_set_fields: [type: :joints],
    schema: [
      joints: [
        type: {:or, [{:in, [:all]}, {:list, :atom}]},
        default: :all,
        doc: "The joints to show, in this order, or `:all` movable joints."
      ],
      title: [type: :string, doc: ~s(#{@title_doc} "Joints" unless given.)],
      span: @span
    ]
  }

  @commands %Spark.Dsl.Entity{
    name: :commands,
    describe: """
    Run and cancel commands, grouped by category. A list chooses which
    commands to offer but not their order: categories are in the order the
    robot declares them, with uncategorised commands last, and each
    category's commands are in alphabetical order. Compiling the robot fails
    if a listed command doesn't exist.
    """,
    examples: ["commands()", "commands [:home, :stow]"],
    target: Panel,
    args: [{:optional, :commands, :all}],
    auto_set_fields: [type: :commands],
    schema: [
      commands: [
        type: {:or, [{:in, [:all]}, {:list, :atom}]},
        default: :all,
        doc: "The commands to offer, or `:all` of them."
      ],
      title: [type: :string, doc: ~s(#{@title_doc} "Commands" unless given.)],
      span: @span
    ]
  }

  @parameters %Spark.Dsl.Entity{
    name: :parameters,
    describe: """
    The parameter editor. List groups by their top-level name, or by path for
    a nested group, so `parameters [[:servos, :left_wheel]]` shows that group
    and the groups inside it. A bridge's name shows its remote parameters. Compiling the robot
    fails if a listed group or bridge isn't in its `parameters` section;
    `:all` also shows the groups its components register when it runs.
    """,
    examples: ["parameters()", "parameters [:balance, [:servos, :left_wheel]]"],
    target: Panel,
    args: [{:optional, :groups, :all}],
    auto_set_fields: [type: :parameters],
    schema: [
      groups: [
        type: {:or, [{:in, [:all]}, {:list, {:or, [:atom, {:list, :atom}]}}]},
        default: :all,
        doc: "The groups to show, or `:all` of them."
      ],
      title: [type: :string, doc: ~s(#{@title_doc} "Parameters" unless given.)],
      span: @span
    ]
  }

  @drive %Spark.Dsl.Entity{
    name: :drive,
    describe: """
    Hold-to-drive with the keyboard or an on-screen pad, calling `publish`
    on every tick and `stop` when driving stops. Ticks stop if the browser
    goes away, and `stop` may then never be called, so `publish` should keep
    the robot moving only briefly. The functions are looked up when the panel
    is shown, which says if they're missing. See `BB.LiveView.Drive`.
    """,
    examples: ["drive publish: {MyRobot.Drive, :tick}, stop: {MyRobot.Drive, :stop}"],
    target: Panel,
    auto_set_fields: [type: :drive],
    schema:
      BB.LiveView.Drive.schema() ++
        [
          title: [type: :string, doc: ~s(#{@title_doc} "Drive" unless given.)],
          span: @span
        ]
  }

  @event_stream %Spark.Dsl.Entity{
    name: :event_stream,
    describe: """
    The messages the robot publishes, live: a topic per publishing path with
    its rate, and a stream to filter and pause.
    """,
    examples: ["event_stream()", "event_stream filter: [:command, :state_machine]"],
    target: Panel,
    auto_set_fields: [type: :event_stream],
    schema: [
      filter: [
        type: {:list, :atom},
        doc: """
        Only show messages whose path begins with one of these: `:sensor`,
        `:command`, `:param` or `:state_machine`. Every message when left
        out.
        """
      ],
      title: [type: :string, doc: ~s(#{@title_doc} "Events" unless given.)],
      span: @span
    ]
  }

  @panel %Spark.Dsl.Entity{
    name: :panel,
    describe: """
    A panel module: one of `bb_liveview`'s own — `BB.LiveView.Panel.BatteryState`,
    `BB.LiveView.Panel.Imu`, `BB.LiveView.Panel.PowerState` or
    `BB.LiveView.Panel.Range` — or one you write with `use BB.LiveView.Panel`.

    Its options become assigns, as do `id`, `title` and `robot_module`.
    Those three, and `event`, `message`, `messages`, `module` and `myself`,
    can't be options. Options are checked against the module's `options_schema/0`, if it
    has one: when the robot compiles if the module can be loaded by then, and
    otherwise when the panel is shown, which then says what's wrong. An
    option called `sensor` must name one of the robot's sensors.
    """,
    examples: [
      "panel MyAppWeb.WeatherPanel",
      "panel {BB.LiveView.Panel.PowerState, sensor: :battery}, title: \"Battery\""
    ],
    target: Panel,
    args: [:component],
    auto_set_fields: [type: :custom],
    transform: {Panel, :split_component, []},
    schema: [
      component: [
        type: {:or, [:atom, {:tuple, [:atom, :keyword_list]}]},
        required: true,
        doc: "The panel module, or `{module, options}`."
      ],
      title: [
        type: :string,
        doc: """
        #{@title_doc} The last part of the module's name unless given, such
        as "PowerState".
        """
      ],
      span: @span
    ]
  }

  @panels [
    @camera,
    @commands,
    @drive,
    @event_stream,
    @joints,
    @panel,
    @parameters,
    @visualisation
  ]

  @main %Spark.Dsl.Entity{
    name: :main,
    describe: """
    The large region of a split screen. One panel fills it; several share
    it, with a tab for each, labelled with its title, in the order they are
    declared. A screen has at most one `main`, which needs at least one
    panel.
    """,
    examples: [
      """
      main do
        visualisation()
        camera()
      end
      """
    ],
    target: Region,
    auto_set_fields: [region: :main],
    entities: [panels: @panels]
  }

  @side %Spark.Dsl.Entity{
    name: :side,
    describe: """
    The narrower region beside `main`, whose panels stack in the order they
    are declared. It takes the screen's full width when there is no `main`,
    and goes under `main` on a narrow window. A screen has at most one
    `side`, which needs at least one panel.
    """,
    examples: [
      """
      side do
        commands()
        joints()
      end
      """
    ],
    target: Region,
    auto_set_fields: [region: :side],
    entities: [panels: @panels]
  }

  @screen %Spark.Dsl.Entity{
    name: :screen,
    describe: """
    A screen of the dashboard, shown as a tab in the status strip. Tabs are
    in the order screens are declared, and the first is shown first;
    `?screen=<name>` in the dashboard's URL opens another. `:alarms` and
    `:events` are taken by the dashboard's own Alarms and Events screens.

    A `:split` screen puts its panels in `main`, `side` or both. A `:grid`
    screen holds its panels directly, filled in row by row with each
    panel's `span`. A row is never shorter than its tallest panel, and rows
    stretch to fill the screen when there's room.

    Panels written directly in `screen` are only for `:grid` screens; on a
    `:split` screen they go in `main` or `side`.
    """,
    examples: [
      """
      screen :operate do
        main do
          visualisation()
        end

        side do
          joints()
        end
      end
      """,
      """
      screen :monitor do
        layout :grid
        columns 3

        camera :head_camera, span: {2, 2}
        joints()
        commands()
      end
      """
    ],
    target: Screen,
    args: [:name],
    identifier: :name,
    entities: [main: [@main], side: [@side], panels: @panels],
    singleton_entity_keys: [:main, :side],
    schema: [
      name: [
        type: :atom,
        required: true,
        doc: "The screen's name, unique among the robot's screens and used in `?screen=`."
      ],
      title: [
        type: :string,
        doc: """
        The tab's label. Defaults to the name in words: `:arm_status` is
        "Arm status".
        """
      ],
      layout: [
        type: {:in, [:split, :grid]},
        default: :split,
        doc: "`:split` into `main` and `side` regions, or a `:grid` of panels."
      ],
      columns: [
        type: :pos_integer,
        doc: "How many columns a `:grid` screen has: 4 unless given. Only for `:grid` screens."
      ]
    ]
  }

  @dashboard %Spark.Dsl.Section{
    name: :dashboard,
    describe: """
    The screens of the robot's `bb_liveview` dashboard. Declaring any
    replaces the default screens; the Alarms screen, while Alarmist is
    running, and the Events screen are always added after them.
    `BB.Unit` is imported, for `~u(...)` in panel options.
    """,
    examples: [
      """
      dashboard do
        screen :operate do
          main do
            visualisation()
          end

          side do
            commands()
            joints()
          end
        end

        screen :tune do
          main do
            parameters()
          end
        end
      end
      """
    ],
    imports: [BB.Unit],
    entities: [@screen]
  }

  use Extension,
    sections: [@dashboard],
    transformers: [BB.LiveView.Dashboard.Transformers.ValidateDashboard]

  @alarms %Screen{
    name: :alarms,
    title: "Alarms",
    layout: :grid,
    columns: 1,
    panels: [%Panel{type: :alarms}]
  }

  @events %Screen{
    name: :events,
    title: "Events",
    layout: :grid,
    columns: 1,
    panels: [%Panel{type: :event_stream}]
  }

  @doc """
  The screens a robot's dashboard shows: the ones it declares, or
  `default_screens/1` when it declares none, followed by the Alarms screen,
  when the node keeps alarms, and the Events screen.

  ## Options

    * `:alarms?` - whether Alarmist is running, so there are alarms to show
      (see `BB.LiveView.Alarms`). The Alarms screen is only shown when it
      is.
    * `:cameras?` - whether the robot has cameras. Default screens only
      include a camera panel when it does.
    * `:parameters?` - whether the robot has parameters. Default screens
      only include Tune when it does.
  """
  @spec screens(module(), keyword()) :: [Screen.t()]
  def screens(robot, opts \\ []) do
    case declared_screens(robot) do
      [] -> default_screens(opts)
      screens -> screens
    end
    |> Enum.concat(if(opts[:alarms?], do: [@alarms], else: []))
    |> Enum.concat([@events])
  end

  @doc "The screens a robot declares in its `dashboard` section."
  @spec declared_screens(module()) :: [Screen.t()]
  def declared_screens(robot) do
    if Code.ensure_loaded?(robot) and function_exported?(robot, :spark_dsl_config, 0),
      do: Extension.get_entities(robot, [:dashboard]),
      else: []
  end

  @doc """
  The screens of a robot that declares none: **Operate**, with the 3D view
  and cameras over commands and joints, and **Tune**, with the parameter
  editor, if the robot has parameters. There is no drive panel, since
  driving needs functions only the robot's own `dashboard` section can
  name.

  Takes the same options as `screens/2`. The robot's own parameters and
  those its components register are only known once it runs, so the caller
  says whether there are any.
  """
  @spec default_screens(keyword()) :: [Screen.t()]
  def default_screens(opts \\ []) do
    main =
      [%Panel{type: :visualisation}] ++
        if(opts[:cameras?], do: [%Panel{type: :camera}], else: [])

    operate = %Screen{
      name: :operate,
      main: %Region{region: :main, panels: main},
      side: %Region{region: :side, panels: [%Panel{type: :commands}, %Panel{type: :joints}]}
    }

    tune = %Screen{
      name: :tune,
      main: %Region{region: :main, panels: [%Panel{type: :parameters}]}
    }

    if opts[:parameters?], do: [operate, tune], else: [operate]
  end
end
