# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Dashboard.Screen do
  @moduledoc """
  A screen of the dashboard: one tab in the status strip.

  A `:split` screen has a `main` region, a `side` region, or both; a `:grid`
  screen lays its panels out in `columns` columns, each panel taking `span`
  cells.
  """

  alias BB.LiveView.Dashboard.{Panel, Region}

  defstruct [
    :__identifier__,
    :__spark_metadata__,
    :columns,
    :main,
    :name,
    :side,
    :title,
    layout: :split,
    panels: []
  ]

  @type t :: %__MODULE__{
          __identifier__: term(),
          __spark_metadata__: term(),
          columns: pos_integer() | nil,
          layout: :split | :grid,
          main: Region.t() | nil,
          name: atom(),
          panels: [Panel.t()],
          side: Region.t() | nil,
          title: String.t() | nil
        }

  @doc "The label shown on the screen's tab."
  @spec title(t()) :: String.t()
  def title(%__MODULE__{title: title}) when is_binary(title), do: title

  def title(%__MODULE__{name: name}) do
    name
    |> Atom.to_string()
    |> String.replace("_", " ")
    |> String.capitalize()
  end

  @doc "How many columns a `:grid` screen has."
  @spec columns(t()) :: pos_integer()
  def columns(%__MODULE__{columns: nil}), do: 4
  def columns(%__MODULE__{columns: columns}), do: columns

  @doc "Every panel on the screen, in the order they are declared."
  @spec panels(t()) :: [Panel.t()]
  def panels(%__MODULE__{layout: :grid, panels: panels}), do: panels

  def panels(%__MODULE__{main: main, side: side}),
    do: region_panels(main) ++ region_panels(side)

  @doc "The panels in one region of a split screen."
  @spec region_panels(Region.t() | nil) :: [Panel.t()]
  def region_panels(nil), do: []
  def region_panels(%Region{panels: panels}), do: panels
end
