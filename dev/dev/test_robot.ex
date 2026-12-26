# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule Dev.TestRobot do
  @moduledoc false

  # A simulated WidowX-200 style robot arm for development and testing.
  #
  # Based on the WidowX-200 5-DOF robot arm kinematic structure but without
  # any hardware controllers - purely for UI testing and visualization.
  #
  # Its dashboard declares every panel the dashboard has, all together on the
  # **Kitchen sink** screen, with commands, a remote parameter bridge, a
  # tracker drawing over the camera and made-up battery, power, IMU and range
  # readings so each panel has something to show.

  use BB, extensions: [BB.LiveView.Dashboard]
  import BB.Unit

  alias BB.LiveView.Panel

  settings do
    name(:test_robot)
  end

  commands do
    category :motion do
      concurrency_limit(1)
    end

    category :lights do
      concurrency_limit(2)
    end

    command :patrol do
      handler(BB.LiveView.CommandRobot.RunForever)
      allowed_states([:disarmed, :idle])
      category(:motion)
    end

    command :wander do
      handler(BB.LiveView.CommandRobot.RunForever)
      allowed_states([:disarmed, :idle])
      category(:motion)
    end

    command :home do
      handler(BB.LiveView.CommandRobot.Echo)
      category(:motion)
    end

    command :blink do
      handler(BB.LiveView.CommandRobot.RunForever)
      allowed_states([:disarmed, :idle])
      category(:lights)
    end

    command :say do
      handler(BB.LiveView.CommandRobot.Echo)
      allowed_states([:disarmed, :idle])

      argument :message, :string do
        required(true)
      end

      argument :times, :integer do
        default(1)
      end
    end
  end

  parameters do
    group :balance do
      param(:kp, type: :float, default: 1.0, min: 0.0, max: 10.0)
      param(:ki, type: :float, default: 0.1, min: 0.0, max: 10.0)
      param(:kd, type: :float, default: 0.05, min: 0.0, max: 10.0)

      param(:catch_angle,
        type: {:unit, :degree},
        default: ~u(2 degree),
        min: ~u(1 degree),
        max: ~u(30 degree)
      )

      param(:enabled, type: :boolean, default: true)
    end

    group :drive do
      param(:authority,
        type: {:unit, :degree},
        default: ~u(2 degree),
        min: ~u(0 degree),
        max: ~u(12 degree)
      )

      param(:ramp, type: :float, default: 8.0)
      param(:release, type: :integer, default: 32, min: 1, max: 180)
      param(:mode, type: :atom, default: :normal)
      param(:reverse, type: :boolean, default: false)
      param(:label, type: :string, default: "drive")
      param(:boost, type: :float, default: 1.5, min: 1.0, max: 3.0)
    end

    # Its remote parameters are set by `Dev.Application` once it is running.
    bridge(:flight, BB.Test.ParameterBridge)
  end

  dashboard do
    screen :operate do
      main do
        visualisation()
        camera(:head_camera)
      end

      side do
        drive(publish: {Dev.Drive, :tick}, stop: {Dev.Drive, :stop})
        commands()
        joints()
      end
    end

    screen :tune do
      main do
        parameters()
      end
    end

    screen :kitchen_sink do
      title("Kitchen sink")
      layout(:grid)
      columns(4)

      visualisation(span: {2, 2})
      camera(:head_camera, span: {2, 2})
      commands(span: {2, 1})
      drive(publish: {Dev.Drive, :tick}, stop: {Dev.Drive, :stop})
      joints([:waist, :shoulder, :elbow])
      panel({Panel.BatteryState, sensor: :battery}, title: "Battery", span: {2, 1})
      panel({Panel.PowerState, sensor: :power_bus}, title: "Power bus", span: {2, 1})
      panel({Panel.Imu, sensor: :imu}, title: "IMU")
      panel({Panel.Range, sensor: :sonar, refresh_rate: ~u(10 hertz)}, title: "Sonar")

      panel({DevWeb.KitchenSinkPanel, greeting: "Hello from a custom panel"},
        title: "Custom panel",
        span: {2, 1}
      )

      parameters([:balance, :flight], span: {4, 1})
      event_stream(filter: [:command, :sensor], title: "Commands and sensors", span: {4, 1})
    end
  end

  sensors do
    sensor(:battery, {Dev.Readings, kind: :battery})
  end

  topology do
    link :base_link do
      sensor(:imu, {Dev.Readings, kind: :imu})
      sensor(:power_bus, {Dev.Readings, kind: :power})
      sensor(:sonar, {Dev.Readings, kind: :range})
      # A real `bb_camera` camera with no hardware behind it, previewed over
      # WebRTC exactly as a USB camera would be.
      sensor(:head_camera, {BB.Camera.Synthetic, width: 640, height: 480, clock: {:rate, 30}})
      sensor(:tracker, {Dev.Tracker, camera: [:base_link, :head_camera]})

      visual do
        origin do
          z(~u(0.036 meter))
        end

        cylinder do
          radius(~u(0.04 meter))
          height(~u(0.072 meter))
        end

        material do
          name(:base_grey)

          color do
            red(0.3)
            green(0.3)
            blue(0.3)
            alpha(1.0)
          end
        end
      end

      joint :waist do
        type(:revolute)

        origin do
          z(~u(0.072 meter))
        end

        limit do
          lower(~u(-180 degree))
          upper(~u(180 degree))
          effort(~u(8 newton_meter))
          velocity(~u(180 degree_per_second))
        end

        link :shoulder_link do
          visual do
            origin do
              z(~u(0.019 meter))
            end

            box do
              x(~u(0.05 meter))
              y(~u(0.045 meter))
              z(~u(0.038 meter))
            end

            material do
              name(:shoulder_black)

              color do
                red(0.1)
                green(0.1)
                blue(0.1)
                alpha(1.0)
              end
            end
          end

          joint :shoulder do
            type(:revolute)

            origin do
              z(~u(0.03865 meter))
            end

            axis do
              roll(~u(90 degree))
            end

            limit do
              lower(~u(-108 degree))
              upper(~u(113 degree))
              effort(~u(18 newton_meter))
              velocity(~u(180 degree_per_second))
            end

            link :upper_arm_link do
              visual do
                origin do
                  x(~u(0.025 meter))
                  z(~u(0.1 meter))
                end

                box do
                  x(~u(0.035 meter))
                  y(~u(0.035 meter))
                  z(~u(0.2 meter))
                end

                material do
                  name(:upper_arm_silver)

                  color do
                    red(0.7)
                    green(0.7)
                    blue(0.75)
                    alpha(1.0)
                  end
                end
              end

              joint :elbow do
                type(:revolute)

                origin do
                  x(~u(0.05 meter))
                  z(~u(0.2 meter))
                end

                axis do
                  roll(~u(90 degree))
                end

                limit do
                  lower(~u(-108 degree))
                  upper(~u(93 degree))
                  effort(~u(13 newton_meter))
                  velocity(~u(180 degree_per_second))
                end

                link :forearm_link do
                  visual do
                    origin do
                      x(~u(0.1 meter))
                    end

                    box do
                      x(~u(0.2 meter))
                      y(~u(0.035 meter))
                      z(~u(0.035 meter))
                    end

                    material do
                      name(:forearm_silver)

                      color do
                        red(0.7)
                        green(0.7)
                        blue(0.75)
                        alpha(1.0)
                      end
                    end
                  end

                  joint :wrist_angle do
                    type(:revolute)

                    origin do
                      x(~u(0.2 meter))
                    end

                    axis do
                      roll(~u(90 degree))
                    end

                    limit do
                      lower(~u(-100 degree))
                      upper(~u(123 degree))
                      effort(~u(5 newton_meter))
                      velocity(~u(180 degree_per_second))
                    end

                    link :wrist_link do
                      visual do
                        origin do
                          x(~u(0.0325 meter))
                        end

                        box do
                          x(~u(0.065 meter))
                          y(~u(0.035 meter))
                          z(~u(0.035 meter))
                        end

                        material do
                          name(:wrist_black)

                          color do
                            red(0.1)
                            green(0.1)
                            blue(0.1)
                            alpha(1.0)
                          end
                        end
                      end

                      joint :wrist_rotate do
                        type(:revolute)

                        origin do
                          x(~u(0.065 meter))
                        end

                        axis do
                          pitch(~u(90 degree))
                        end

                        limit do
                          lower(~u(-180 degree))
                          upper(~u(180 degree))
                          effort(~u(1 newton_meter))
                          velocity(~u(180 degree_per_second))
                        end

                        link :gripper_link do
                          visual do
                            origin do
                              x(~u(0.02 meter))
                            end

                            box do
                              x(~u(0.04 meter))
                              y(~u(0.05 meter))
                              z(~u(0.025 meter))
                            end

                            material do
                              name(:gripper_dark)

                              color do
                                red(0.2)
                                green(0.2)
                                blue(0.2)
                                alpha(1.0)
                              end
                            end
                          end

                          joint :gripper do
                            type(:prismatic)

                            origin do
                              x(~u(0.0415 meter))
                            end

                            axis do
                              pitch(~u(90 degree))
                            end

                            limit do
                              lower(~u(0.015 meter))
                              upper(~u(0.037 meter))
                              effort(~u(5 newton))
                              velocity(~u(0.05 meter_per_second))
                            end

                            link :left_finger_link do
                              visual do
                                origin do
                                  x(~u(0.02 meter))
                                  y(~u(0.015 meter))
                                end

                                box do
                                  x(~u(0.04 meter))
                                  y(~u(0.01 meter))
                                  z(~u(0.02 meter))
                                end

                                material do
                                  name(:finger_grey)

                                  color do
                                    red(0.4)
                                    green(0.4)
                                    blue(0.4)
                                    alpha(1.0)
                                  end
                                end
                              end

                              joint :ee_fixed do
                                type(:fixed)

                                origin do
                                  x(~u(0.0385 meter))
                                end

                                link(:ee_link)
                              end
                            end
                          end
                        end
                      end
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end
end
