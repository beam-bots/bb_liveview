// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

import { test } from "node:test";
import assert from "node:assert/strict";

import { addSample, sparklinePoints } from "../../js/sparkline/history.js";

test("a sample is added to the end", () => {
  const samples = addSample([{ at: 0, value: 1 }], 2, 1_000, 60_000);
  assert.deepEqual(samples, [
    { at: 0, value: 1 },
    { at: 1_000, value: 2 },
  ]);
});

test("samples out of the window are forgotten, but for the one the line enters from", () => {
  const samples = [
    { at: 0, value: 1 },
    { at: 10_000, value: 2 },
    { at: 20_000, value: 3 },
  ];

  assert.deepEqual(addSample(samples, 4, 75_000, 60_000), [
    { at: 10_000, value: 2 },
    { at: 20_000, value: 3 },
    { at: 75_000, value: 4 },
  ]);
});

test("nothing to draw without samples", () => {
  assert.equal(sparklinePoints([], 1_000, 60_000), null);
});

test("the newest reading holds until now", () => {
  const { line } = sparklinePoints(
    [
      { at: 0, value: 0 },
      { at: 30_000, value: 10 },
    ],
    60_000,
    60_000,
  );

  assert.equal(line, "0,96 50,4 100,4");
});

test("a flat line sits in the middle", () => {
  const { line } = sparklinePoints([{ at: 30_000, value: 5 }], 60_000, 60_000);
  assert.equal(line, "50,50 100,50");
});

test("min and max fix the scale, and readings beyond them are clamped", () => {
  const { line } = sparklinePoints(
    [
      { at: 0, value: 5 },
      { at: 60_000, value: 20 },
    ],
    60_000,
    60_000,
    { min: 0, max: 10 },
  );

  assert.equal(line, "0,50 100,4 100,4");
});

test("a sample from before the window starts at its left edge", () => {
  const { line } = sparklinePoints([{ at: 0, value: 1 }], 90_000, 60_000);
  assert.equal(line, "0,50 100,50");
});

test("the area closes along the bottom", () => {
  const { area } = sparklinePoints([{ at: 30_000, value: 5 }], 60_000, 60_000);
  assert.equal(area, "50,100 50,50 100,50 100,100");
});
