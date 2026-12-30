#!/bin/sh
# Runs every test. Needs the luau command.
set -e
cd "$(dirname "$0")/.."
plugin=wallpaper-theming
luau tests/remap.luau
luau tests/service.luau -a "$(cat $plugin/service.luau)" "$(cat $plugin/lib/copies.luau)" \
  "$(cat $plugin/lib/magick.luau)" "$(cat $plugin/lib/remap.luau)"
