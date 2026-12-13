// SPDX-FileCopyrightText: 2025 James Harton
// SPDX-License-Identifier: Apache-2.0

import { Socket } from "phoenix";
import { LiveSocket } from "phoenix_live_view";

import { trackDevicePixel } from "./pixels/device_pixel";

import { CameraPlayer } from "./hooks/camera_player";
import { CopyText } from "./hooks/copy_text";
import { DrivePad } from "./hooks/drive_pad";
import { Elapsed } from "./hooks/elapsed";
import { EventHistogram } from "./hooks/event_histogram";
import { Sparkline } from "./hooks/sparkline";
import { ThemeToggle } from "./hooks/theme_toggle";
import { Visualisation } from "./hooks/visualisation";

const Hooks = {
  CameraPlayer,
  CopyText,
  DrivePad,
  Elapsed,
  EventHistogram,
  Sparkline,
  ThemeToggle,
  Visualisation,
};

trackDevicePixel(window);

const csrfToken = document
  .querySelector("meta[name='csrf-token']")
  ?.getAttribute("content");

const liveSocket = new LiveSocket("/live", Socket, {
  params: { _csrf_token: csrfToken },
  hooks: Hooks,
});

liveSocket.connect();

window.liveSocket = liveSocket;

export { Hooks };
