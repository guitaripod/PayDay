#!/usr/bin/env python3
"""Photographs Pay Day's ten iPhone Duo App Store pictures in every language.

A country's pictures tell the story its listing tells: where people search for a viewer they open with a received file,
where they search for a maker with the document it makes. They land in store/shots/duo/<locale>/NN-screen-pose.png,
over all four Duo sizes, and go up raw, since App Store Connect takes the Duo sizes unframed.

Changing the pose is the slow step, so each pose is set once and photographed in every language. A picture that is
already in WORK is kept, so a run that stopped goes on where it was and a deleted one is taken again.

Usage: tools/demo/capture_duo_raws.py APP_PATH FILES WORK --on UDID [UDID ...] [--settle SECONDS] [LOCALE ...]
APP_PATH is a debug build for the simulator, made with the iOS 27.1 SDK or later, FILES the folder make_files.py wrote.
Several simulators share the languages.
"""
import argparse
import importlib.util
import os
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

from markets import APP, BUNDLE, MARKETS, launch_arguments, variables

VIEWER = [
    ("book-landscape", "{0}"), ("inner-portrait", "{1}"), ("inner-landscape", "quote"), ("book-landscape", "{2}"),
    ("inner-portrait", "{3}"), ("laptop-portrait", "receipt"), ("outer-portrait", "{0}"), ("outer-portrait", "{2}"),
    ("outer-landscape", "{3}"), ("outer-landscape", "quote"),
]
MAKER = [
    ("inner-landscape", "{0}"), ("inner-portrait", "{1}"), ("book-landscape", "{0}-form"), ("inner-landscape", "business"),
    ("laptop-portrait", "{2}"), ("inner-portrait", "list"), ("outer-portrait", "{0}"), ("outer-portrait", "list"),
    ("outer-landscape", "{1}"), ("outer-landscape", "{3}"),
]
STORIES = {
    "it": (VIEWER, "received", "signers", "mail", "changed"),
    "en-GB": (VIEWER, "mail", "signers", "order", "received"),
    **dict.fromkeys(("de-DE", "pl", "nl-NL"), (VIEWER, "received", "received", "mail", "changed")),
    **dict.fromkeys(("en-US", "ja"), (MAKER, "receipt", "quote", "invoice", "mail")),
    "es-MX": (MAKER, "quote", "receipt", "invoice", "received"),
    "fr-FR": (MAKER, "quote", "invoice", "receipt", "received"),
    **dict.fromkeys(("es-ES", "pt-BR", "ko", "zh-Hant", "zh-Hans"), (MAKER, "quote", "invoice", "receipt", "mail")),
    **dict.fromkeys(("sv", "no", "da", "fi"), (MAKER, "invoice", "quote", "receipt", "received")),
}


def pictures(locale):
    """A language's ten pictures in their order, as (file name, pose, screen)."""
    plan, *screens = STORIES[locale]
    shown = [(pose, screen.format(*screens)) for pose, screen in plan]
    return [(f"{number:02d}-{screen}-{pose}.png", pose, screen) for number, (pose, screen) in enumerate(shown, 1)]


def load_capture():
    """The iphone-duo skill's capture.py as a module: it knows the poses, the sizes and the simulator's quirks."""
    path = os.environ.get("DUO_CAPTURE", os.path.expanduser("~/.claude/skills/iphone-duo/scripts/capture.py"))
    spec = importlib.util.spec_from_file_location("duo_capture", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def photograph(capture, duo, screen, locale, size, path, files, settle):
    """Takes one picture and returns what went wrong, or nothing. A picture of the wrong size or a black one is taken
    again with a longer wait."""
    problem, draft = "", path + ".part.png"
    for attempt in range(3):
        duo.launch(variables(screen, locale, files), launch_arguments(locale))
        time.sleep(settle + attempt * 3)
        status, output = duo.duoctl("screenshot", draft)
        if status or not os.path.exists(draft):
            problem = output.strip()[-80:] or "no screenshot"
        elif capture.SLOT_SIZES.get(capture.image_size(draft)) != size:
            problem = f"it came out at {capture.image_size(draft)}"
        elif capture.is_black(draft):
            problem = "it is black"
        else:
            capture.strip_alpha(draft)
            os.replace(draft, path)
            return ""
    return problem


def work(capture, udid, locales, arguments):
    """One simulator's share: every pose once, and in it every picture its languages want."""
    duo, problems = capture.Duo(udid, BUNDLE, arguments.settle), []
    subprocess.run(["xcrun", "simctl", "install", udid, arguments.app], check=True)
    duo.override_status_bar()
    duo.set_appearance("light")
    duo.neutral = (variables("dashboard", "en-US", arguments.files), launch_arguments("en-US"))
    duo.launch(*duo.neutral)
    time.sleep(8)
    for state, hinge, orientation, size in capture.STATES:
        wanted = [(locale, name, screen) for locale in locales for name, pose, screen in pictures(locale)
                  if pose == state and not os.path.exists(os.path.join(arguments.work, locale, name))]
        if not wanted:
            continue
        duo.bring_neutral()
        posed, note = duo.set_pose(hinge, orientation, state)
        print(time.strftime("%H:%M:%S"), udid[:8], state, len(wanted), note, flush=True)
        if not posed:
            problems.append(f"{state}: the simulator did not take the pose")
            continue
        for locale, name, screen in wanted:
            os.makedirs(os.path.join(arguments.work, locale), exist_ok=True)
            problem = photograph(capture, duo, screen, locale, size, os.path.join(arguments.work, locale, name), arguments.files, arguments.settle)
            if problem:
                problems.append(f"{locale}/{name}: {problem}")
    duo.clear_status_bar()
    return problems


def install(work_folder, locale):
    """Replaces the language's set in the store folder once all of its pictures are there."""
    names = [name for name, _, _ in pictures(locale)]
    missing = [name for name in names if not os.path.exists(os.path.join(work_folder, locale, name))]
    if missing:
        return f"{locale} lacks {', '.join(missing)}"
    target = os.path.join(APP, "store", "shots", "duo", locale)
    shutil.rmtree(target, ignore_errors=True)
    os.makedirs(target)
    for name in names:
        shutil.copy(os.path.join(work_folder, locale, name), target)
    return ""


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("app")
    parser.add_argument("files")
    parser.add_argument("work")
    parser.add_argument("locales", nargs="*", metavar="locale")
    parser.add_argument("--on", nargs="+", required=True, metavar="UDID")
    parser.add_argument("--settle", type=float, default=3)
    arguments = parser.parse_args()
    locales = arguments.locales or list(MARKETS)
    capture = load_capture()
    shares = [locales[index::len(arguments.on)] for index in range(len(arguments.on))]
    with ThreadPoolExecutor(len(arguments.on)) as pool:
        jobs = [pool.submit(work, capture, udid, share, arguments) for udid, share in zip(arguments.on, shares)]
        problems = [problem for job in jobs for problem in job.result()]
    problems += [problem for problem in (install(arguments.work, locale) for locale in locales) if problem]
    print("\n".join(problems) if problems else f"{len(locales)} languages, {10 * len(locales)} pictures")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
