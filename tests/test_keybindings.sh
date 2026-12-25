#!/bin/bash

set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMP_ROOT="$(mktemp -d)"
readonly TEST_DIR TEMP_ROOT
trap 'rm -rf -- "$TEMP_ROOT"' EXIT

export HOME="$TEMP_ROOT/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
export CAPTURE_FILE="$TEMP_ROOT/editor-args"

readonly BINDINGS_FILE="$XDG_CONFIG_HOME/hypr/bindings.lua"
readonly MOCK_BIN="$TEMP_ROOT/bin"
readonly EDITOR_STATE="$XDG_STATE_HOME/omarchy/defaults/editor"

mkdir -p "$(dirname "$BINDINGS_FILE")" "$(dirname "$EDITOR_STATE")" \
  "$MOCK_BIN"
printf '%s\n' \
  '-- Personal application bindings' \
  'o.bind("SUPER + A", "Browser", { omarchy = "browser" })' \
  'o.bind(' \
  '  "SUPER + SHIFT + ALT + M",' \
  '  "My renamed player",' \
  '  { tui = "cliamp", focus = true }' \
  ')' >"$BINDINGS_FILE"
printf 'nvim\n' >"$EDITOR_STATE"

mock() {
  printf '%s\n' '#!/bin/bash' "$2" >"$MOCK_BIN/$1"
  chmod 0755 "$MOCK_BIN/$1"
}

# The first captured line names the launcher.
for launcher in omarchy-launch-editor omarchy-launch-tui setsid; do
  mock "$launcher" \
    "printf '%s\\n' $launcher \"\$@\" >\"\$CAPTURE_FILE\""
done
for command in omarchy-notification-send nvim nano micro hx code; do
  mock "$command" 'exit 0'
done

expect() {
  local expected
  PATH="$MOCK_BIN:$PATH" "$TEST_DIR/../open-keybindings.sh"
  expected="$(printf '%s\n' "$@")"
  [[ $(<"$CAPTURE_FILE") == "$expected" ]] || {
    printf 'not ok - expected:\n%s\ngot:\n%s\n' \
      "$expected" "$(<"$CAPTURE_FILE")" >&2
    exit 1
  }
}

# Runs what the terminal would run and checks what the editor receives.
expect_terminal() {
  local launched
  PATH="$MOCK_BIN:$PATH" "$TEST_DIR/../open-keybindings.sh"
  mapfile -t launched <"$CAPTURE_FILE"
  [[ ${launched[0]} == omarchy-launch-tui ]]
  [[ ${launched[1]} == "--app-id=org.omarchy.$1" ]]
  if printf '%s\n' "${launched[@]}" | grep -q '^+'; then
    printf 'not ok - Ghostty drops arguments that start with +\n' >&2
    exit 1
  fi
  mock "$1" "printf '%s\\n' $1 \"\$@\" >\"\$CAPTURE_FILE\""
  PATH="$MOCK_BIN:$PATH" "${launched[@]:2}"
  [[ $(<"$CAPTURE_FILE") == "$(printf '%s\n' "$1" +2 "$BINDINGS_FILE")" ]]
}

expect omarchy-launch-tui nvim -c 3 -c "normal! zz" "$BINDINGS_FILE"

printf '%s\n' \
  '-- Personal application bindings' \
  'o.bind("F10", "Another name", { tui = "cliamp", focus = true })' \
  >"$BINDINGS_FILE"

expect omarchy-launch-tui nvim -c 2 -c "normal! zz" "$BINDINGS_FILE"

printf '%s\n' \
  '-- cliamp opens below' \
  'o.bind("F12", "Drop-down", { tui = "cliamp --auto-play", focus = true })' \
  'o.bind("F9", "Other", { tui = "cliamp-extra" })' \
  >"$BINDINGS_FILE"

expect omarchy-launch-tui nvim -c 2 -c "normal! zz" "$BINDINGS_FILE"

printf 'ok - renamed table-form keybinding editor target\n'

printf 'nano\n' >"$EDITOR_STATE"
expect_terminal nano
printf 'micro\n' >"$EDITOR_STATE"
expect_terminal micro
printf 'hx\n' >"$EDITOR_STATE"
expect omarchy-launch-editor "$BINDINGS_FILE:2:1"
printf 'code\n' >"$EDITOR_STATE"
expect setsid uwsm-app -- code --goto "$BINDINGS_FILE:2:1"

# Omarchy 4.6 defaults to Plain, with no saved choice on a new install.
printf 'plain\n' >"$EDITOR_STATE"
expect omarchy-launch-editor "$BINDINGS_FILE"
rm -f -- "$EDITOR_STATE"
expect omarchy-launch-editor "$BINDINGS_FILE"

printf 'ok - keybinding line reaches each editor\n'
