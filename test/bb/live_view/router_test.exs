# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.RouterTest do
  use BB.LiveView.ConnCase

  describe "bb_dashboard/2 macro" do
    test "generates routes at the specified path", %{conn: conn} do
      conn = get(conn, "/robot")
      assert html_response(conn, 200)
    end

    test "serves asset routes", %{conn: conn} do
      conn = get(conn, "/robot/__bb_assets__/dashboard.css")
      assert response(conn, 200)
      assert response_content_type(conn, :css)
    end

    test "returns 404 for non-existent assets", %{conn: conn} do
      conn = get(conn, "/robot/__bb_assets__/nonexistent.css")
      assert response(conn, 404)
    end

    test "warns about `:drive`, saying where it went, and still compiles" do
      warning =
        ExUnit.CaptureIO.capture_io(:stderr, fn ->
          compile_router(robot: BB.LiveView.TestRobot, drive: [publish: {M, :f}, stop: {M, :g}])
        end)

      assert warning =~ "no longer takes `:drive`"
      assert warning =~ "mix igniter.apply_upgrades bb_liveview:0.6.2:0.7.0"
    end

    test "refuses an option it doesn't know" do
      assert_raise ArgumentError, ~r/unknown option `:colour`/, fn ->
        compile_router(robot: BB.LiveView.TestRobot, colour: :red)
      end
    end
  end

  defp compile_router(opts) do
    name = Module.concat(__MODULE__, "Router#{System.unique_integer([:positive])}")

    Code.compile_quoted(
      quote do
        defmodule unquote(name) do
          use Phoenix.Router
          import BB.LiveView.Router

          bb_dashboard("/", unquote(opts))
        end
      end
    )
  end
end
