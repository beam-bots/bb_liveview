// SPDX-FileCopyrightText: 2026 James Harton
// SPDX-License-Identifier: Apache-2.0

import { test } from "node:test";
import assert from "node:assert/strict";

import { copyText } from "../../js/clipboard/copy_text.js";

test("writes the text to the clipboard", async () => {
  const written = [];
  const clipboard = { writeText: async (text) => written.push(text) };

  assert.equal(await copyText(clipboard, "param :kp, default: 1.0"), true);
  assert.deepEqual(written, ["param :kp, default: 1.0"]);
});

test("reports a missing clipboard", async () => {
  assert.equal(await copyText(undefined, "text"), false);
  assert.equal(await copyText({}, "text"), false);
});

test("reports a clipboard that refuses the write", async () => {
  const clipboard = {
    writeText: async () => {
      throw new Error("NotAllowedError");
    },
  };

  assert.equal(await copyText(clipboard, "text"), false);
});
