// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

// Browsers only offer the async Clipboard API in a secure context, and a
// robot's dashboard is often served over plain HTTP on a local network, so a
// missing or refusing clipboard is reported rather than thrown.
export async function copyText(clipboard, text) {
  if (typeof clipboard?.writeText !== "function") return false;

  try {
    await clipboard.writeText(text);
    return true;
  } catch (_) {
    return false;
  }
}
