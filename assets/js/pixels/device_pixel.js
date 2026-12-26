// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

// One screen pixel, in CSS pixels. At a device pixel ratio of 1.25 a CSS
// pixel covers 1.25 screen pixels, so sizes rounded to whole CSS pixels still
// land between screen pixels; rounded to this, they don't.
export function devicePixel(ratio) {
  return `${1 / ratio}px`;
}

// Publishes `devicePixel` as `--bb-device-px` on the root element, and again
// whenever the ratio changes, as it does on zooming or moving the window to
// another screen. CSS can't read the ratio itself.
export function trackDevicePixel(window) {
  const root = window.document.documentElement;

  const update = () => {
    const ratio = window.devicePixelRatio;
    root.style.setProperty("--bb-device-px", devicePixel(ratio));
    window
      .matchMedia(`(resolution: ${ratio}dppx)`)
      .addEventListener("change", update, { once: true });
  };

  update();
}
