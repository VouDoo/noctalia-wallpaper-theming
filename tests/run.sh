#!/bin/sh
# Runs every test. Needs the luau command.
set -e
cd "$(dirname "$0")/.."
plugin=wallpaper-tint
luau tests/gradient.luau
luau tests/service.luau -a "$(cat $plugin/service.luau)" "$(cat $plugin/lib/copies.luau)" \
  "$(cat $plugin/lib/gradient.luau)" "$(cat $plugin/lib/magick.luau)"
