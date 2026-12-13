// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

import { barAt, dragWindow } from "../event_stream/histogram.js";

// Dragging across the event stream's chart selects a window of seconds. The
// server pauses the view and draws the selection, so all this does is say
// which bars the drag covers, once per change.
export const EventHistogram = {
  mounted() {
    this.el.addEventListener("pointerdown", (event) => {
      this.el.setPointerCapture(event.pointerId);
      this.start = this.barAt(event);
      this.selected = null;
      this.select(this.start);
    });

    this.el.addEventListener("pointermove", (event) => {
      if (this.start !== undefined) this.select(this.barAt(event));
    });

    const finish = () => {
      this.start = undefined;
    };

    this.el.addEventListener("pointerup", finish);
    this.el.addEventListener("pointercancel", finish);
  },

  barAt(event) {
    const bars = Number.parseInt(this.el.dataset.bars, 10);
    return barAt(event.clientX, this.el.getBoundingClientRect(), bars);
  },

  select(bar) {
    const window = dragWindow(this.start, bar, this.selected);
    if (!window) return;

    this.selected = window;
    this.pushEventTo(this.el, "select_window", window);
  },
};
