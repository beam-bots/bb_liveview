// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

// The bar under a pointer at `x`, for a chart spanning `left` to
// `left + width` with `bars` bars. A pointer captured by the chart keeps
// reporting past its edges, so the answer is clamped to the first or last bar.
export function barAt(x, { left, width }, bars) {
  const bar = Math.floor(((x - left) / width) * bars);
  return Math.max(0, Math.min(bars - 1, bar));
}

// The window from the bar a drag started on to the one it is over now, or
// null when that is the window already selected.
export function dragWindow(start, current, previous) {
  const from = Math.min(start, current);
  const to = Math.max(start, current);

  if (previous && previous.from === from && previous.to === to) return null;
  return { from, to };
}
