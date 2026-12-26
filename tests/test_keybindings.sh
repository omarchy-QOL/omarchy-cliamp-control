#!/bin/bash

set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMP_ROOT="$(mktemp -d)"
readonly TEST_DIR TEMP_ROOT
trap 'rm -rf -- "$TEMP_ROOT"' EXIT

export XDG_CONFIG_HOME="$TEMP_ROOT/.config"
export CAPTURE_DIR="$TEMP_ROOT/capture"
readonly BINDINGS_FILE="$XDG_CONFIG_HOME/hypr/bindings.lua"
readonly MOCK_BIN="$TEMP_ROOT/bin"

mkdir -p "$(dirname "$BINDINGS_FILE")" "$CAPTURE_DIR" "$MOCK_BIN"
for command in omarchy-launch-editor omarchy-notification-send; do
  printf '%s\n' '#!/bin/bash' \
    "printf '%s\\n' \"\$@\" >\"\$CAPTURE_DIR/$command\"" >"$MOCK_BIN/$command"
  chmod 0755 "$MOCK_BIN/$command"
done

# Any extra argument breaks an editor: Omarchy's launcher takes files only.
expect() {
  local label="$1" message="$2"
  PATH="$MOCK_BIN:$PATH" "$TEST_DIR/../open-keybindings.sh"
  [[ $(<"$CAPTURE_DIR/omarchy-launch-editor") == "$BINDINGS_FILE" ]] || {
    printf 'not ok - %s: the editor must get the file alone\n' "$label" >&2
    exit 1
  }
  [[ $(tail -n 1 "$CAPTURE_DIR/omarchy-notification-send") == "$message" ]] || {
    printf 'not ok - %s: %s\n' "$label" \
      "$(<"$CAPTURE_DIR/omarchy-notification-send")" >&2
    exit 1
  }
  printf 'ok - %s\n' "$label"
}

printf '%s\n' \
  '-- Personal application bindings' \
  'o.bind("SUPER + A", "Browser", { omarchy = "browser" })' \
  'o.bind(' \
  '  "SUPER + SHIFT + ALT + M",' \
  '  "My renamed player",' \
  '  { tui = "cliamp", focus = true }' \
  ')' >"$BINDINGS_FILE"
expect "names the line of a multi-line binding" "$BINDINGS_FILE, line 3"

printf '%s\n' \
  '-- cliamp opens below' \
  'o.bind("F12", "Drop-down", { tui = "cliamp --auto-play", focus = true })' \
  'o.bind("F9", "Other", { tui = "cliamp-extra" })' >"$BINDINGS_FILE"
expect "finds a binding that passes flags" "$BINDINGS_FILE, line 2"

printf '%s\n' '-- no bindings of my own' >"$BINDINGS_FILE"
expect "names no line without an own binding" "$BINDINGS_FILE"

rm -f -- "$BINDINGS_FILE"
expect "opens a missing file" "$BINDINGS_FILE"
