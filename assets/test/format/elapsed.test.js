// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

import { test } from "node:test";
import assert from "node:assert/strict";

import { formatElapsed } from "../../js/format/elapsed.js";

test("minutes and seconds under an hour", () => {
  assert.equal(formatElapsed(0), "0:00");
  assert.equal(formatElapsed(4_999), "0:04");
  assert.equal(formatElapsed(72_000), "1:12");
});

test("hours once an hour has passed", () => {
  assert.equal(formatElapsed(3_600_000), "1:00:00");
  assert.equal(formatElapsed(3_725_000), "1:02:05");
});

test("a start time in the future reads as zero", () => {
  assert.equal(formatElapsed(-5_000), "0:00");
});
