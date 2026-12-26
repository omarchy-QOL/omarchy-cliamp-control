#!/bin/bash

set -euo pipefail

readonly CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
readonly BINDINGS_FILE="${1:-$CONFIG_HOME/hypr/bindings.lua}"

# The editor is the user's choice and Omarchy's launcher takes only a file, so
# the notification names the line instead of the editor jumping there.
line=
if [[ -r $BINDINGS_FILE ]]; then
  line=$(awk '
    {
      line = tolower($0)
      if (line ~ /^[[:space:]]*(o|hl)\.bind[[:space:]]*\(/) {
        bind_start = NR
      }
      matches_description = line ~ /music tui/
      matches_command = line ~ /(omarchy-launch-(or-focus-)?tui[[:space:]]+cliamp)/
      matches_tui = line ~ /tui[[:space:]]*=[[:space:]]*["\047]cliamp["\047[:space:]]/
      if (matches_description || matches_command || matches_tui) {
        print (bind_start > 0 ? bind_start : NR)
        exit
      }
    }
  ' "$BINDINGS_FILE")
fi

if command -v omarchy-notification-send >/dev/null 2>&1; then
  omarchy-notification-send -u low "Editing CLIamp keybinding" \
    "$BINDINGS_FILE${line:+, line $line}" || true
fi

exec omarchy-launch-editor "$BINDINGS_FILE"
