#!/bin/sh
# Copyright 2026 Elloramir.
# SPDX-License-Identifier: AGPL-3.0-only

# Opens a player that was just built, with a plugin that ends it after a second, and fails when no
# picture of the window comes out. It writes in the data/ of that player. On GitHub what it printed
# goes to the page of the run too.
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
log=$data/smoke.log
trap 'rm -rf "$plugin" "$data/smoke.png" "$log"' EXIT

fail() {
    cat "$log"
    echo "$1" >&2
    if [ -n "$GITHUB_ACTIONS" ]; then
        echo "::error::$1: $(tail -n 30 "$log" | tr '\n' '|')"
    fi
    exit 1
}

"$program" > "$log" 2>&1 &
running=$!
waited=0
while kill -0 $running 2> /dev/null; do
    if [ $waited -ge $SECONDS_TO_END ]; then
        kill $running
        fail "it did not end in $SECONDS_TO_END seconds"
    fi
    sleep 1
    waited=$((waited + 1))
done
wait $running || fail "it ended with error $?"
[ -s "$data/smoke.png" ] || fail "no picture of the window came out"

cat "$log"
echo "it opened, drew and ended"
