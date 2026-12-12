// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

import { test } from "node:test";
import assert from "node:assert/strict";

import {
  parseColour,
  relativeLuminance,
  sceneTheme,
} from "../../js/visualisation/theme.js";

test("parses six- and three-digit hex", () => {
  assert.deepEqual(parseColour("#2a2c34"), { r: 42, g: 44, b: 52 });
  assert.deepEqual(parseColour("  #FfF "), { r: 255, g: 255, b: 255 });
});

test("parses rgb() and rgba() as browsers serialise them", () => {
  assert.deepEqual(parseColour("rgb(207, 203, 212)"), { r: 207, g: 203, b: 212 });
  assert.deepEqual(parseColour("rgba(1, 2, 3, 0.5)"), { r: 1, g: 2, b: 3 });
  assert.deepEqual(parseColour("rgb(1 2 3)"), { r: 1, g: 2, b: 3 });
});

test("anything else is not a colour it can read", () => {
  assert.equal(parseColour("oklch(0.8 0.1 150)"), null);
  assert.equal(parseColour("#12345"), null);
  assert.equal(parseColour(""), null);
  assert.equal(parseColour(undefined), null);
});

test("luminance runs from black to white", () => {
  assert.equal(relativeLuminance({ r: 0, g: 0, b: 0 }), 0);
  assert.equal(relativeLuminance({ r: 255, g: 255, b: 255 }), 1);
});

test("the scene takes its colours from the tokens", () => {
  const theme = sceneTheme({
    feed: "#2a2c34",
    line: "#3c3d47",
    lineStrong: "#8d829f",
  });

  assert.equal(theme.background, 0x2a2c34);
  assert.equal(theme.grid, 0x3c3d47);
  assert.equal(theme.gridCentre, 0x8d829f);
});

test("a dark background gets more ambient light than a light one", () => {
  const dark = sceneTheme({ feed: "#2a2c34", line: "#3c3d47", lineStrong: "#8d829f" });
  const light = sceneTheme({ feed: "#cfcbd4", line: "#bdb8c4", lineStrong: "#5c5768" });

  assert.ok(dark.ambientIntensity > light.ambientIntensity);
  assert.ok(dark.fillIntensity > light.fillIntensity);
});

test("unreadable lines fall back to the background", () => {
  const theme = sceneTheme({ feed: "#cfcbd4", line: "", lineStrong: undefined });

  assert.equal(theme.grid, 0xcfcbd4);
  assert.equal(theme.gridCentre, 0xcfcbd4);
});
