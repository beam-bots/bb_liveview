// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

// A sparkline's history and its drawing, kept free of the DOM so they can
// be tested in Node. A sample is `{ at, value }`, with `at` in milliseconds.

// Adds a reading and forgets those that have scrolled out of the window,
// except the newest of them, which the line enters the window from.
export function addSample(samples, value, at, windowMs) {
  const all = [...samples, { at, value }];
  const start = at - windowMs;
  const firstInside = all.findIndex((sample) => sample.at >= start);

  return firstInside > 0 ? all.slice(firstInside - 1) : all;
}

// The line and the area under it, as SVG points in a 100 × 100 box that
// spans the last `windowMs` up to `now`. The newest reading holds until
// `now`. Without a `min` and `max` the line is scaled to the readings, and
// a flat line sits in the middle. Returns `null` with nothing to draw.
export function sparklinePoints(samples, now, windowMs, { min = null, max = null } = {}) {
  if (samples.length === 0) return null;

  const values = samples.map((sample) => sample.value);
  const low = min ?? Math.min(...values);
  const high = max ?? Math.max(...values);
  const start = now - windowMs;

  const x = (at) => clamp(((at - start) / windowMs) * 100, 0, 100);
  const y = (value) =>
    high === low ? 50 : 96 - clamp((value - low) / (high - low), 0, 1) * 92;

  const held = [...samples, { at: now, value: samples[samples.length - 1].value }];
  const points = held.map(({ at, value }) => [x(at), y(value)]);
  const line = points.map(([px, py]) => `${round(px)},${round(py)}`).join(" ");
  const [firstX] = points[0];
  const [lastX] = points[points.length - 1];

  return { line, area: `${round(firstX)},100 ${line} ${round(lastX)},100` };
}

function clamp(value, low, high) {
  return Math.min(Math.max(value, low), high);
}

function round(value) {
  return Math.round(value * 100) / 100;
}
