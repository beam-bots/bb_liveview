# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

defmodule BB.LiveView.Components.EventStreamTest do
  use BB.LiveView.FeatureCase

  describe "event stream component" do
    test "fills the events screen", %{conn: conn} do
      conn
      |> visit("/robot?screen=events")
      |> assert_has("[data-panel=events-event_stream] .bb-panel-title", text: "Events")
      |> assert_has("[data-panel=events-event_stream] [data-role=event-stream]")
    end

    test "displays pause button", %{conn: conn} do
      conn
      |> visit("/robot?screen=events")
      |> assert_has("[data-role=toggle-pause]", text: "Pause")
    end

    test "displays clear button", %{conn: conn} do
      conn
      |> visit("/robot?screen=events")
      |> assert_has("[data-role=clear-messages]", text: "Clear")
    end

    test "displays message count", %{conn: conn} do
      conn
      |> visit("/robot?screen=events")
      |> assert_has("[data-role=event-count]", text: "0 messages")
    end

    test "offers the topics and stream views, starting on topics", %{conn: conn} do
      conn
      |> visit("/robot?screen=events")
      |> assert_has("[data-role=event-view][aria-pressed=true]", text: "Topics")
      |> assert_has("[data-role=event-view][aria-pressed=false]", text: "Stream")
      |> click_button("Stream")
      |> assert_has("[data-role=event-view][aria-pressed=true]", text: "Stream")
      |> assert_has("[data-role=toggle-group]")
    end

    test "shows waiting message when no events", %{conn: conn} do
      conn
      |> visit("/robot?screen=events")
      |> assert_has(".bb-empty-state-message", text: "Waiting for messages...")
    end

    test "clicking pause changes button text to resume", %{conn: conn} do
      conn
      |> visit("/robot?screen=events")
      |> click_button("Pause")
      |> assert_has("[data-role=toggle-pause]", text: "Resume")
    end

    test "shows paused message when paused with no events", %{conn: conn} do
      conn
      |> visit("/robot?screen=events")
      |> click_button("Pause")
      |> assert_has(".bb-empty-state-message", text: "Paused - no new messages")
    end
  end
end
