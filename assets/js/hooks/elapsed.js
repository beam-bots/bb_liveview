// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

import { formatElapsed } from "../format/elapsed.js";

// Counts up from `data-since` (ISO 8601) once a second, so the server
// needn't re-render a running command's duration.
export const Elapsed = {
  mounted() {
    this.render();
    this.timer = setInterval(() => this.render(), 1000);
  },

  destroyed() {
    clearInterval(this.timer);
  },

  render() {
    this.el.textContent = formatElapsed(Date.now() - Date.parse(this.el.dataset.since));
  },
};
