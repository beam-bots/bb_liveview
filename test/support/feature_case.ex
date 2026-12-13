# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.FeatureCase do
  @moduledoc false

  use ExUnit.CaseTemplate

  using do
    quote do
      import PhoenixTest

      @endpoint BB.LiveView.TestEndpoint
    end
  end

  setup _tags do
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
