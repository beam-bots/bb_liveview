// SPDX-FileCopyrightText: 2026 James Harton
//
// SPDX-License-Identifier: Apache-2.0

/**
 * The parts of a camera's annotation overlay that don't need a browser: which
 * layers are up and when they expire, and what SVG draws each one.
 *
 * A layer arrives from the server as
 * `{layer, width, height, ttl, primitives}`. It replaces whatever that layer
 * held; with no primitives, or with no time left, it clears it. `ttl` is in
 * milliseconds and `null` for a layer that doesn't expire. It is counted from
 * when the browser hears it, because the server measured it from the frame's
 * capture time on a clock this page can't read.
 *
 * Shapes are described as `{tag, attributes, children, text}` rather than
 * built, so this module can be exercised without a DOM.
 */

export const SVG_NS = "http://www.w3.org/2000/svg";

// Monospaced, so a label's background can be sized without measuring it:
// most monospace faces advance close to 0.6em per character.
const LABEL_FONT = "ui-monospace, SFMono-Regular, Menlo, monospace";
const LABEL_ADVANCE = 0.6;
const LABEL_DESCENT = 0.25;

export function applyLayer(layers, { layer, width, height, ttl, primitives }, now) {
  const next = new Map(layers);

  if (primitives.length === 0 || (ttl !== null && ttl <= 0)) {
    next.delete(layer);
  } else {
    next.set(layer, { width, height, primitives, expiresAt: ttl === null ? Infinity : now + ttl });
  }

  return next;
}

export function expireLayers(layers, now) {
  return new Map([...layers].filter(([, { expiresAt }]) => expiresAt > now));
}

export function nextExpiry(layers) {
  return Math.min(Infinity, ...[...layers.values()].map(({ expiresAt }) => expiresAt));
}

// The layers the viewer has switched off, read from the toggles the server
// renders: their `aria-pressed` is flipped in the browser and nowhere else.
export function hiddenLayers(toggles) {
  return new Set(
    [...toggles]
      .filter((toggle) => toggle.getAttribute("aria-pressed") === "false")
      .map((toggle) => toggle.dataset.layer),
  );
}

// Every layer is scaled the way the video's picture is, so it lines up with
// the picture rather than with the element box around it.
export function preserveAspectRatio(objectFit) {
  switch (objectFit) {
    case "fill":
      return "none";
    case "cover":
      return "xMidYMid slice";
    default:
      return "xMidYMid meet";
  }
}

export function layerShape(layer, name, objectFit) {
  return {
    tag: "svg",
    attributes: {
      "data-layer": name,
      viewBox: `0 0 ${layer.width} ${layer.height}`,
      preserveAspectRatio: preserveAspectRatio(objectFit),
    },
    children: layer.primitives.flatMap(primitiveShapes),
  };
}

export function primitiveShapes(primitive) {
  switch (primitive.kind) {
    case "points":
      return pointsShapes(primitive);
    case "circle":
      return [circleShape(primitive)];
    case "text":
      return textShapes(primitive);
    default:
      return [];
  }
}

export function colour(colour) {
  if (colour == null) return "none";
  const channel = (value) => Math.round(value * 255);
  return `rgba(${channel(colour.red)}, ${channel(colour.green)}, ${channel(colour.blue)}, ${colour.alpha})`;
}

function pointsShapes({ type, points, outline_color, fill_color, thickness }) {
  const stroke = {
    stroke: colour(outline_color),
    "stroke-width": thickness,
    "stroke-linejoin": "round",
    "stroke-linecap": "round",
  };

  switch (type) {
    case "points":
      return points.map(([cx, cy]) => ({
        tag: "circle",
        attributes: { cx, cy, r: thickness / 2, fill: colour(outline_color) },
      }));
    case "line_strip":
      return [{ tag: "polyline", attributes: { points: pointList(points), fill: "none", ...stroke } }];
    case "line_loop":
      return [{ tag: "polygon", attributes: { points: pointList(points), fill: colour(fill_color), ...stroke } }];
    case "line_list":
      return [{ tag: "path", attributes: { d: segments(points), fill: "none", ...stroke } }];
    default:
      return [];
  }
}

function circleShape({ position: [cx, cy], diameter, outline_color, fill_color, thickness }) {
  return {
    tag: "circle",
    attributes: {
      cx,
      cy,
      r: diameter / 2,
      fill: colour(fill_color),
      stroke: colour(outline_color),
      "stroke-width": thickness,
    },
  };
}

// Foxglove places a label by its bottom-left corner, which is where SVG puts
// text's baseline start; the background reaches a little below the baseline
// to take in descenders.
function textShapes({ position: [x, y], text, font_size, text_color, background_color }) {
  const label = {
    tag: "text",
    attributes: { x, y, fill: colour(text_color), "font-size": font_size, "font-family": LABEL_FONT },
    text,
  };

  if (background_color == null) return [label];

  const background = {
    tag: "rect",
    attributes: {
      x,
      y: y - font_size,
      width: text.length * font_size * LABEL_ADVANCE,
      height: font_size * (1 + LABEL_DESCENT),
      fill: colour(background_color),
    },
  };

  return [background, label];
}

function pointList(points) {
  return points.map(([x, y]) => `${x},${y}`).join(" ");
}

function segments(points) {
  const pairs = [];
  for (let i = 0; i + 1 < points.length; i += 2) {
    const [[x1, y1], [x2, y2]] = [points[i], points[i + 1]];
    pairs.push(`M${x1},${y1} L${x2},${y2}`);
  }
  return pairs.join(" ");
}
