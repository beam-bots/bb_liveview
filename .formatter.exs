# SPDX-FileCopyrightText: 2025 James Harton
#
# SPDX-License-Identifier: Apache-2.0

# Used by "mix format"
spark_locals_without_parens = [
  camera: 0,
  camera: 1,
  camera: 2,
  columns: 1,
  commands: 0,
  commands: 1,
  commands: 2,
  drive: 0,
  drive: 1,
  event_stream: 0,
  event_stream: 1,
  filter: 1,
  groups: 1,
  joints: 0,
  joints: 1,
  joints: 2,
  layout: 1,
  main: 0,
  main: 1,
  panel: 1,
  panel: 2,
  parameters: 0,
  parameters: 1,
  parameters: 2,
  publish: 1,
  rate: 1,
  screen: 1,
  screen: 2,
  side: 0,
  side: 1,
  span: 1,
  stop: 1,
  throttle_scale: 1,
  title: 1,
  turn_scale: 1,
  visualisation: 0,
  visualisation: 1
]

locals_without_parens = spark_locals_without_parens ++ [bb_dashboard: 2]

[
  import_deps: [:bb, :spark],
  inputs: ["{mix,.formatter}.exs", "{config,lib,test}/**/*.{ex,exs}"],
  locals_without_parens: locals_without_parens,
  export: [locals_without_parens: locals_without_parens]
]
