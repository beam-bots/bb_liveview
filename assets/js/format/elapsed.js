// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

// "m:ss" under an hour, "h:mm:ss" from then on. Negative spans, from a clock
// that runs behind the robot's, read as zero.
export function formatElapsed(milliseconds) {
  const total = Math.max(0, Math.floor(milliseconds / 1000));
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const seconds = String(total % 60).padStart(2, "0");

  return hours > 0
    ? `${hours}:${String(minutes).padStart(2, "0")}:${seconds}`
    : `${minutes}:${seconds}`;
}
