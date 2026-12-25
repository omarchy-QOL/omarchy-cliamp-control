#!/bin/bash

set -euo pipefail

readonly CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
readonly STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
readonly BINDINGS_FILE="${1:-$CONFIG_HOME/hypr/bindings.lua}"
readonly EDITOR_STATE="$STATE_HOME/omarchy/defaults/editor"

target_line=1
if [[ -r $BINDINGS_FILE ]]; then
  target_line=$(awk '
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

  if [[ -z $target_line ]]; then
    target_line=$(awk 'END { print NR + 1 }' "$BINDINGS_FILE")
  fi
fi

editor=
if [[ -s $EDITOR_STATE ]]; then
  read -r editor <"$EDITOR_STATE" || true
fi
command -v "${editor:-none}" >/dev/null 2>&1 || editor=
editor_name="${editor##*/}"

if command -v omarchy-notification-send >/dev/null 2>&1; then
  omarchy-notification-send -u low \
    "Editing CLIamp keybinding" "$BINDINGS_FILE:$target_line"
fi

# omarchy-launch-editor puts "--" before its arguments, so options would open
# as files. Editors that need one for the line are started directly. Ghostty
# drops arguments that start with "+", so none may reach the terminal.
case "$editor_name" in
  nvim|vim)
    exec omarchy-launch-tui "$editor" -c "$target_line" -c "normal! zz" \
      "$BINDINGS_FILE"
    ;;
  nano|micro)
    # shellcheck disable=SC2016 # expanded by the inner shell
    exec omarchy-launch-tui --app-id="org.omarchy.$editor_name" \
      sh -c 'exec "$1" "+$2" "$3"' _ "$editor" "$target_line" "$BINDINGS_FILE"
    ;;
  hx|helix|subl|zed)
    exec omarchy-launch-editor "$BINDINGS_FILE:$target_line:1"
    ;;
  code|codium)
    exec setsid uwsm-app -- "$editor" --goto "$BINDINGS_FILE:$target_line:1"
    ;;
  *)
    exec omarchy-launch-editor "$BINDINGS_FILE"
    ;;
esac
