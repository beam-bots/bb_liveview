# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Dashboard.Panel do
  @moduledoc """
  A panel on a dashboard screen.

  Every panel entity — `visualisation`, `camera`, `joints`, `commands`,
  `parameters`, `drive`, `event_stream` and `panel` — builds one of these,
  with `type` saying which. Only the fields that panel type takes are set.
  """

  defstruct [
    :__identifier__,
    :__spark_metadata__,
    :camera,
    :component,
    :filter,
    :title,
    :type,
    commands: :all,
    groups: :all,
    joints: :all,
    options: [],
    span: {1, 1}
  ]

  @type type ::
          :camera
          | :commands
          | :custom
          | :drive
          | :event_stream
          | :joints
          | :parameters
          | :visualisation

  @type t :: %__MODULE__{
          __identifier__: term(),
          __spark_metadata__: term(),
          camera: atom() | nil,
          commands: :all | [atom()],
          component: module() | nil,
          filter: [atom()] | nil,
          groups: :all | [atom() | [atom()]],
          joints: :all | [atom()],
          options: keyword(),
          span: {pos_integer(), pos_integer()},
          title: String.t() | nil,
          type: type()
        }

  @doc false
  @spec split_component(t()) :: {:ok, t()}
  def split_component(%__MODULE__{component: {component, options}} = panel),
    do: {:ok, %{panel | component: component, options: options}}

  def split_component(%__MODULE__{} = panel), do: {:ok, panel}
end
