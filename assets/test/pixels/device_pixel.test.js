// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

import { test } from "node:test";
import assert from "node:assert/strict";

import { devicePixel, trackDevicePixel } from "../../js/pixels/device_pixel.js";

test("a screen pixel is a CSS pixel at a ratio of one", () => {
  assert.equal(devicePixel(1), "1px");
});

test("a screen pixel is a fraction of a CSS pixel on a scaled screen", () => {
  assert.equal(devicePixel(1.25), "0.8px");
  assert.equal(devicePixel(2), "0.5px");
});

function fakeWindow(ratio) {
  const listeners = [];
  const properties = {};

  return {
    devicePixelRatio: ratio,
    properties,
    queries: [],
    document: {
      documentElement: { style: { setProperty: (name, value) => (properties[name] = value) } },
    },
    matchMedia(query) {
      this.queries.push(query);
      return { addEventListener: (_event, listener) => listeners.push(listener) };
    },
    changeRatio(newRatio) {
      this.devicePixelRatio = newRatio;
      listeners.splice(0).forEach((listener) => listener());
    },
  };
}

test("publishes the screen pixel on the root element", () => {
  const window = fakeWindow(1.25);
  trackDevicePixel(window);

  assert.equal(window.properties["--bb-device-px"], "0.8px");
});

test("publishes it again when the ratio changes, and watches the new ratio", () => {
  const window = fakeWindow(1.25);
  trackDevicePixel(window);
  window.changeRatio(2);

  assert.equal(window.properties["--bb-device-px"], "0.5px");
  assert.deepEqual(window.queries, ["(resolution: 1.25dppx)", "(resolution: 2dppx)"]);
});
