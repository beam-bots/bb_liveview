// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

import { addSample, sparklinePoints } from "../sparkline/history.js";

const SVG = "http://www.w3.org/2000/svg";

// Keeps a reading's recent history in the browser: the server renders each
// new reading into `data-value` and `data-sample`, and this adds it to the
// line. It redraws once a second too, so the line scrolls while the reading
// holds steady.
export const Sparkline = {
  mounted() {
    this.samples = [];
    this.svg = document.createElementNS(SVG, "svg");
    this.svg.setAttribute("viewBox", "0 0 100 100");
    this.svg.setAttribute("preserveAspectRatio", "none");
    this.svg.setAttribute("aria-hidden", "true");
    this.area = document.createElementNS(SVG, "polygon");
    this.area.setAttribute("class", "bb-sparkline-area");
    this.line = document.createElementNS(SVG, "polyline");
    this.line.setAttribute("class", "bb-sparkline-line");
    this.svg.append(this.area, this.line);
    this.el.append(this.svg);

    this.addReading();
    this.timer = setInterval(() => this.draw(), 1000);
  },

  updated() {
    this.addReading();
  },

  destroyed() {
    clearInterval(this.timer);
  },

  addReading() {
    const { value, sample } = this.el.dataset;
    if (sample === this.lastSample) return;
    this.lastSample = sample;

    const reading = Number.parseFloat(value);
    if (Number.isFinite(reading)) {
      this.samples = addSample(this.samples, reading, Date.now(), this.windowMs());
    }

    this.draw();
  },

  draw() {
    const { min, max } = this.el.dataset;
    const points = sparklinePoints(this.samples, Date.now(), this.windowMs(), {
      min: optionalNumber(min),
      max: optionalNumber(max),
    });

    this.line.setAttribute("points", points ? points.line : "");
    this.area.setAttribute("points", points ? points.area : "");
  },

  windowMs() {
    return Number.parseFloat(this.el.dataset.window) * 1000;
  },
};

function optionalNumber(value) {
  const number = Number.parseFloat(value);
  return Number.isFinite(number) ? number : null;
}
