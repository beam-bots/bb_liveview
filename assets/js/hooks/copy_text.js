// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

import { copyText } from "../clipboard/copy_text.js";

const FEEDBACK_MS = 1500;

// Copies the element's `data-text` when it is clicked, and says so on the
// element for a moment.
export const CopyText = {
  mounted() {
    this.label = this.el.textContent;

    this.onClick = async () => {
      const text = this.el.dataset.text ?? "";
      const copied = (await copyText(navigator.clipboard, text)) || copyBySelection(text);

      this.el.textContent = copied ? "Copied" : "Couldn't copy";
      clearTimeout(this.timer);
      this.timer = setTimeout(() => {
        this.el.textContent = this.label;
      }, FEEDBACK_MS);
    };

    this.el.addEventListener("click", this.onClick);
  },

  destroyed() {
    clearTimeout(this.timer);
    this.el.removeEventListener("click", this.onClick);
  },
};

// Outside a secure context the only way to the clipboard is copying a
// selection, which needs the text in the document.
function copyBySelection(text) {
  const area = document.createElement("textarea");
  area.value = text;
  area.setAttribute("readonly", "");
  area.style.position = "fixed";
  area.style.opacity = "0";
  document.body.append(area);
  area.select();

  try {
    return document.execCommand("copy");
  } catch (_) {
    return false;
  } finally {
    area.remove();
  }
}
