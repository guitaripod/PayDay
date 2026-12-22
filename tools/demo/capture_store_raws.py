#!/usr/bin/env python3
"""Photographs the screens Pay Day's App Store pictures are made of, in every language, on 6.9-inch simulators.

Usage: tools/demo/capture_store_raws.py APP_PATH FILES OUT_DIR --on UDID [UDID ...] [--only SCREEN ...] [LOCALE ...]

APP_PATH is a debug build for the simulator, FILES the folder tools/demo/make_files.py wrote. Which screens a language
needs is read from its captions. Several simulators share the languages. Writes OUT_DIR/<locale>/<screen>.png, which
marketing/compose_store_shots.py frames and captions.
"""
import argparse
import os
import queue
import subprocess
import sys
import threading
import time

from markets import BUNDLE, MARKETS, launch_arguments, screens_of, variables


def simctl(*arguments, **options):
    return subprocess.run(["xcrun", "simctl", *arguments], capture_output=True, text=True, **options)


def prepare(simulator, app):
    simctl("boot", simulator)
    simctl("bootstatus", simulator, "-b")
    simctl("status_bar", simulator, "override", "--time", "9:41", "--dataNetwork", "wifi", "--wifiBars", "3",
           "--cellularBars", "4", "--batteryState", "discharging", "--batteryLevel", "100")
    simctl("ui", simulator, "appearance", "light")
    simctl("install", simulator, app, check=True)


def show(simulator, locale, screen, files, settle):
    environment = {**os.environ, **{f"SIMCTL_CHILD_{name}": value for name, value in variables(screen, locale, files).items()}}
    simctl("launch", "--terminate-running-process", simulator, BUNDLE, *launch_arguments(locale), env=environment, check=True)
    time.sleep(settle)


def work(simulator, arguments, jobs, problems):
    """Takes languages off the list until none is left. The first launch is slow and shows a way back to the app before
    it, so it is not photographed."""
    try:
        prepare(simulator, arguments.app)
        show(simulator, "en-US", "dashboard", arguments.files, 8)
        while True:
            locale = jobs.get_nowait()
            folder = os.path.join(arguments.out, locale)
            os.makedirs(folder, exist_ok=True)
            for screen in arguments.only or screens_of(locale):
                show(simulator, locale, screen, arguments.files, arguments.settle)
                simctl("io", simulator, "screenshot", os.path.join(folder, f"{screen}.png"), check=True)
            print(time.strftime("%H:%M:%S"), locale, flush=True)
    except queue.Empty:
        simctl("terminate", simulator, BUNDLE)
    except subprocess.CalledProcessError as error:
        problems.append(f"{simulator}: {error.stderr.strip()[-200:]}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("app")
    parser.add_argument("files")
    parser.add_argument("out")
    parser.add_argument("locales", nargs="*", metavar="locale")
    parser.add_argument("--on", nargs="+", required=True, metavar="UDID")
    parser.add_argument("--only", nargs="+", metavar="SCREEN")
    parser.add_argument("--settle", type=float, default=3.5)
    arguments = parser.parse_args()
    jobs, problems = queue.Queue(), []
    for locale in arguments.locales or MARKETS:
        jobs.put(locale)
    threads = [threading.Thread(target=work, args=(simulator, arguments, jobs, problems)) for simulator in arguments.on]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    if problems or not jobs.empty():
        sys.exit("\n".join(problems) or "not every language was photographed")


if __name__ == "__main__":
    main()
