// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

const HEX = /^#([0-9a-f]{3}|[0-9a-f]{6})$/i;
const RGB = /^rgba?\(\s*([\d.]+)[\s,]+([\d.]+)[\s,]+([\d.]+)/i;

/**
 * Parses a CSS colour in the forms a browser serialises a resolved colour to
 * (`#rgb`, `#rrggbb`, `rgb()` and `rgba()`) into 0–255 channels. Returns
 * `null` for anything else.
 */
export function parseColour(value) {
  const colour = String(value ?? "").trim();
  const hex = colour.match(HEX);

  if (hex) {
    const digits =
      hex[1].length === 3
        ? [...hex[1]].map((digit) => digit + digit)
        : hex[1].match(/../g);
    const [r, g, b] = digits.map((pair) => parseInt(pair, 16));
    return { r, g, b };
  }

  const rgb = colour.match(RGB);

  if (rgb) {
    const [r, g, b] = rgb.slice(1, 4).map((channel) => Number(channel));
    return { r, g, b };
  }

  return null;
}

/**
 * WCAG relative luminance of a parsed colour, from 0 (black) to 1 (white).
 */
export function relativeLuminance({ r, g, b }) {
  const [lr, lg, lb] = [r, g, b].map((channel) => {
    const value = channel / 255;
    return value <= 0.03928 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4;
  });

  return 0.2126 * lr + 0.7152 * lg + 0.0722 * lb;
}

/**
 * The scene's palette and light levels for a theme, given its `--bb-feed`,
 * `--bb-line` and `--bb-line-strong` tokens. Colours come back as 24-bit
 * integers. A dark background gets more ambient light, so the robot's shaded
 * faces don't sink into it.
 */
export function sceneTheme({ feed, line, lineStrong }) {
  const background = parseColour(feed) ?? { r: 0, g: 0, b: 0 };
  const darkness = 1 - relativeLuminance(background);

  return {
    background: toHex(background),
    grid: toHex(parseColour(line) ?? background),
    gridCentre: toHex(parseColour(lineStrong) ?? background),
    ambientIntensity: 1 + 1.5 * darkness,
    keyIntensity: 1,
    fillIntensity: 0.5 + 0.3 * darkness,
  };
}

function toHex({ r, g, b }) {
  return (Math.round(r) << 16) | (Math.round(g) << 8) | Math.round(b);
}
