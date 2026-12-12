# SPDX-FileCopyrightText: 2026 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Dashboard.Region do
  @moduledoc """
  The `main` or `side` region of a split screen.

  Several panels in `main` become tabs over one large view; panels in `side`
  stack beside it.
  """

  defstruct [:__identifier__, :__spark_metadata__, :region, panels: []]

  @type t :: %__MODULE__{
          __identifier__: term(),
          __spark_metadata__: term(),
          panels: [BB.LiveView.Dashboard.Panel.t()],
          region: :main | :side
        }
end
