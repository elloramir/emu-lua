#!/usr/bin/env python3
# Copyright 2026 Elloramir.
# SPDX-License-Identifier: AGPL-3.0-only
"""Boots each SWF of tests/swfs offscreen and without network, runs it fast
while it clicks all over it (see harness.lua), and writes tests/README.md with
what the player did wrong.

    python3 tests/scripts/generate.py [--seconds 20] [--jobs 4]
                                      [--limit N] [name ...]

A name runs only the files that contain it, and then README.md is left as it
is. Thumbnails go to tests/misc. Each run has its own copy of the player, so
what the user has in it is not read.

The player is the one of native/bin: build it first, with ./build.sh.

Without network: https://man7.org/linux/man-pages/man1/unshare.1.html
"""
import argparse
import datetime
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor

from PIL import Image

SCRIPTS = os.path.dirname(os.path.abspath(__file__))
TESTS = os.path.dirname(SCRIPTS)
BIN = os.path.join(os.path.dirname(TESTS), "native", "bin")
SWFS = os.path.join(TESTS, "swfs")
MISC = os.path.join(TESTS, "misc")

# of data/, what is of the user and not of the player
OF_USER = ("cache", "shared", "plugins", "settings.json")

# a movie that showed fewer new symbols than this did not get anywhere
NEW_SYMBOLS = 10

# pixels, at most
THUMB_SIZE = (220, 165)

# seconds past the run before the player is killed
GRACE = 30

SETTINGS = {
    "plugins": {"harness": True},
    "showsBar": False,
    "showsFps": False,
    "maxFps": 0,
}

INTRO = """"stuck" is a movie that showed almost nothing new after being
clicked all over, as one that does not leave its preloader; its problem is then
the error it threw the most. "runs" means that it did get somewhere, not that
the game plays or looks as it should."""

# GitHub shrinks the pictures of a wide table: these spaces keep their column
THUMB_COLUMN = "&nbsp;" * 50

TABLE_HEAD = (
    "| " + THUMB_COLUMN + " | Game | Status | Err | Miss "
    "| Frames | Clicks | Speed | First problem |"
)
TABLE_RULE = "|---|---|---|--:|--:|--:|--:|--:|---|"


def main():
    args = parse_args()
    games = games_of(args)
    os.makedirs(MISC, exist_ok=True)

    rows = []
    with ThreadPoolExecutor(args.jobs) as pool:
        def play_one(game):
            return run(game["file"], args.seconds)

        results = pool.map(play_one, games)
        for number, (game, result) in enumerate(zip(games, results), 1):
            rows.append((game["title"], result))

            progress = (number, len(games), result["status"], game["file"])
            print("%4d/%d  %-8s %s" % progress, flush=True)
            if not args.names:
                write_readme(rows, len(games), args.seconds)


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seconds", type=int, default=20)
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--limit", type=int)
    parser.add_argument("names", nargs="*")
    return parser.parse_args()


def games_of(args):
    """The games to run, the most popular first, as the manifest lists them."""
    with open(os.path.join(SWFS, "manifest.json")) as file:
        games = json.load(file)
    games = [g for g in games if is_downloaded(g)]
    if args.names:
        games = [g for g in games if is_named(g, args.names)]
    if not games:
        raise SystemExit("No movie to run. See tests/swfs/extract.py.")
    return games[:args.limit]


def is_downloaded(game):
    return os.path.exists(os.path.join(SWFS, game["file"]))


def is_named(game, names):
    return any(name.lower() in game["file"].lower() for name in names)


def run(name, seconds):
    with tempfile.TemporaryDirectory() as home:
        data = prepare_player(home)
        code = play(home, name, seconds)
        state = read_state(os.path.join(home, "result.json"))
        unread = read_unread(os.path.join(home, "output.txt"))
        thumb = make_thumbnail(os.path.join(data, "shot.png"), name)
    return judge(state, code, unread, thumb)


def prepare_player(home):
    """A copy of the player with only the harness in it. Answers its data/."""
    player = os.path.join(home, "player")
    shutil.copytree(BIN, player, ignore=shutil.ignore_patterns(*OF_USER))
    data = os.path.join(player, "data")
    plugin = os.path.join(data, "plugins", "harness")
    os.makedirs(plugin)
    harness = os.path.join(SCRIPTS, "harness.lua")
    shutil.copy(harness, os.path.join(plugin, "init.lua"))
    with open(os.path.join(data, "settings.json"), "w") as file:
        json.dump(SETTINGS, file)
    return data


def play(home, name, seconds):
    """Runs the player. Answers its exit code, None when it had to be killed."""
    # stdbuf keeps what was printed when the player is killed
    command = [
        "unshare", "-rn",
        "stdbuf", "-oL",
        os.path.join(home, "player", "emulua"), os.path.join(SWFS, name),
    ]

    with open(os.path.join(home, "output.txt"), "wb") as output:
        try:
            done = subprocess.run(
                command,
                env=environment(home, seconds),
                stdout=output,
                stderr=subprocess.STDOUT,
                timeout=seconds + GRACE,
            )
        except subprocess.TimeoutExpired:
            return None

    return done.returncode


def environment(home, seconds):
    env = dict(os.environ)
    env.update(
        EMU_HEADLESS="1",
        TEST_OUT=os.path.join(home, "result.json"),
        TEST_SECONDS=str(seconds),
    )
    env.pop("DISPLAY", None)
    env.pop("WAYLAND_DISPLAY", None)
    return env


def read_state(path):
    try:
        with open(path) as file:
            return json.load(file)
    except (OSError, ValueError):
        return {}


def read_unread(path):
    """The line where the player says it could not open or read the movie."""
    with open(path, errors="replace") as file:
        for line in file:
            if line.startswith("could not "):
                return line.strip()
    return None


def make_thumbnail(shot, name):
    if not os.path.exists(shot):
        return None
    thumb = thumb_name(name)
    with Image.open(shot) as image:
        image = image.convert("RGB")

        # without the black borders around the stage
        stage = image.getbbox()
        if stage:
            image = image.crop(stage)
        image.thumbnail(THUMB_SIZE)
        image.save(os.path.join(MISC, thumb), quality=70, optimize=True)
    return thumb


def thumb_name(name):
    """A short name made from the one of the movie, the same in every run."""
    digest = hashlib.sha1(name.encode()).hexdigest()
    return digest[:12] + ".jpg"


def judge(state, code, unread, thumb):
    # an empty list of Lua can come as {}
    errors = list(state.get("errors") or [])
    missing = list(state.get("missing") or [])
    crashes = list(state.get("crashes") or [])

    problem = next(iter(crashes + errors + missing), "")
    status = status_of(state, code, unread, errors, missing, crashes)
    if status == "stuck" and not problem:
        problem = thrown_of(state)
    if status == "no load":
        problem = unread or problem
    if status == "crash" and not problem:
        problem = "the player ended with code %s" % code

    return {
        "status": status,
        "problem": problem,
        "thumb": thumb,
        "errors": len(errors),
        "missing": len(missing),
        "frames": state.get("frames", 0),
        "clicks": state.get("clicks", 0),
        "speed": state.get("speed", 0),
        "new": state.get("newSymbols", 0),
    }


def status_of(state, code, unread, errors, missing, crashes):
    if crashes or (code is not None and code < 0):
        return "crash"
    if unread or not state.get("started"):
        return "no load"
    if code is None:
        return "hang"
    if not state.get("done"):
        return "crash"
    if errors:
        return "error"
    if state.get("newSymbols", 0) < NEW_SYMBOLS:
        return "stuck"
    if missing:
        return "missing"
    return "runs"


def thrown_of(state):
    """The error the movie threw the most, with how many times."""
    if not state.get("thrownCount"):
        return ""
    return "%dx %s" % (state["thrownCount"], state["thrown"])


def write_readme(rows, total, seconds):
    counts = {}
    for _, result in rows:
        counts[result["status"]] = counts.get(result["status"], 0) + 1
    summary = sorted(counts.items(), key=lambda item: -item[1])

    header = "Written by `tests/scripts/generate.py`, do not edit it."
    run_info = "%s, %d of %d movies, %d s each." % (
        datetime.date.today().isoformat(),
        len(rows),
        total,
        seconds,
    )

    lines = [
        "# Compatibility",
        "",
        header + " " + run_info,
        "",
        ", ".join("%s: %d" % item for item in summary),
        "",
        INTRO,
        "",
        TABLE_HEAD,
        TABLE_RULE,
    ]
    lines += [row_of(title, result) for title, result in rows]
    with open(os.path.join(TESTS, "README.md"), "w") as file:
        file.write("\n".join(lines) + "\n")


def row_of(title, result):
    thumb = "![](misc/%s)" % result["thumb"] if result["thumb"] else ""
    columns = [
        thumb,
        cell(title, 24),
        result["status"].replace(" ", "&nbsp;"),
        str(result["errors"]),
        str(result["missing"]),
        str(result["frames"]),
        str(result["clicks"]),
        "%.0fx" % result["speed"],
        cell(result["problem"], 200),
    ]
    return "| " + " | ".join(columns) + " |"


def cell(text, size):
    """Text that stays in one line of a table."""
    text = " ".join(str(text).split())
    if len(text) > size:
        text = text[:size - 3] + "..."
    for char in "\\|[]<>*_`":
        text = text.replace(char, "\\" + char)
    return text


if __name__ == "__main__":
    main()
