// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

import { test } from "node:test";
import assert from "node:assert/strict";

import { barAt, dragWindow } from "../../js/event_stream/histogram.js";

const chart = { left: 100, width: 600 };

test("the bar under the pointer is counted from the left", () => {
  assert.equal(barAt(100, chart, 60), 0);
  assert.equal(barAt(109.9, chart, 60), 0);
  assert.equal(barAt(110, chart, 60), 1);
  assert.equal(barAt(699, chart, 60), 59);
});

test("a pointer past either edge selects the bar at that edge", () => {
  assert.equal(barAt(20, chart, 60), 0);
  assert.equal(barAt(900, chart, 60), 59);
});

test("a window runs from the earlier bar to the later, whichever way the drag goes", () => {
  assert.deepEqual(dragWindow(40, 10, null), { from: 10, to: 40 });
  assert.deepEqual(dragWindow(10, 40, null), { from: 10, to: 40 });
});

test("a pointer that stays within the selected window asks for nothing", () => {
  assert.equal(dragWindow(10, 40, { from: 10, to: 40 }), null);
  assert.deepEqual(dragWindow(10, 41, { from: 10, to: 40 }), { from: 10, to: 41 });
});
