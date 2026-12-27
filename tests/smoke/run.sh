#!/bin/sh
# Copyright 2026 Elloramir.
# SPDX-License-Identifier: AGPL-3.0-only

# Opens a player that was just built, with a plugin that ends it after a second, and fails when no
# picture of the window comes out. It writes in the data/ of that player.
#
#   tests/smoke/run.sh native/dist/emu-lua/emulua
set -e

SECONDS_TO_END=60

program=$1
data=$(dirname "$program")/data
plugin=$data/plugins/smoke

mkdir -p "$plugin"
cp "$(dirname "$0")/init.lua" "$plugin"
rm -f "$data/smoke.png"
trap 'rm -rf "$plugin" "$data/smoke.png"' EXIT

"$program" &
running=$!
waited=0
while kill -0 $running 2> /dev/null; do
    if [ $waited -ge $SECONDS_TO_END ]; then
        kill $running
        echo "it did not end in $SECONDS_TO_END seconds" >&2
        exit 1
    fi
    sleep 1
    waited=$((waited + 1))
done
wait $running

[ -s "$data/smoke.png" ] || { echo "no picture of the window came out" >&2; exit 1; }
echo "it opened, drew and ended"
