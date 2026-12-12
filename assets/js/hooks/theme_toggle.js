// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

// Flips the document between the dark and light themes and remembers the
// choice. The root layout applies the saved choice before first paint.
export const ThemeToggle = {
  mounted() {
    this.onClick = () => {
      const root = document.documentElement;
      const theme = root.dataset.theme === "light" ? "dark" : "light";
      root.dataset.theme = theme;

      try {
        localStorage.setItem("bb-theme", theme);
      } catch (_) {
        // Storage can be unavailable (private windows); the toggle still works.
      }
    };

    this.el.addEventListener("click", this.onClick);
  },

  destroyed() {
    this.el.removeEventListener("click", this.onClick);
  },
};
