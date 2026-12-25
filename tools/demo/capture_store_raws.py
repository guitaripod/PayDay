#!/usr/bin/env python3
"""Photographs the screens Pay Day's App Store pictures are made of, in every language, on 6.9-inch simulators, or with
--pad on 13-inch iPads held sideways.

Usage: tools/demo/capture_store_raws.py APP_PATH FILES OUT_DIR --on UDID [UDID ...] [--pad] [--only SCREEN ...] [LOCALE ...]

APP_PATH is a debug build for the simulator, FILES the folder tools/demo/make_files.py wrote. Which screens a language
needs is read from its captions. Several simulators share the languages. Writes OUT_DIR/<locale>/<screen>.png, which
marketing/compose_store_shots.py frames and captions. Choose Full Screen Apps in an iPad simulator's Settings, Multitasking &
Gestures first: in Windowed Apps every picture carries the window's corner.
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


def prepare(simulator, app, pad):
    simctl("boot", simulator)
    simctl("bootstatus", simulator, "-b")
    dress_status_bar(simulator)
    simctl("ui", simulator, "appearance", "light")
    if pad:
        turn_sideways(simulator)
    simctl("install", simulator, app, check=True)


def dress_status_bar(simulator):
    simctl("status_bar", simulator, "override", "--time", "9:41", "--dataNetwork", "wifi", "--wifiBars", "3",
           "--cellularBars", "4", "--batteryState", "discharging", "--batteryLevel", "100")


def turn_sideways(simulator):
    subprocess.run(["xcrun", "devicectl", "device", "orientation", "set", "--device", simulator, "landscapeLeft"],
                   capture_output=True, text=True, check=True)


def speak(simulator, locale):
    """Puts the iPad itself in a language, because its status bar writes the date out. The home screen starts again for it."""
    language, region = MARKETS[locale]
    settings = ("spawn", simulator, "defaults", "write", "-g")
    simctl(*settings, "AppleLanguages", "-array", f"{language}-{region}", check=True)
    simctl(*settings, "AppleLocale", f"{language.split('-')[0]}_{region}", check=True)
    simctl("spawn", simulator, "launchctl", "stop", "com.apple.SpringBoard", check=True)
    time.sleep(10)
    dress_status_bar(simulator)
    turn_sideways(simulator)


def show(simulator, locale, screen, files, settle, pad):
    environment = {**os.environ, **{f"SIMCTL_CHILD_{name}": value for name, value in variables(screen, locale, files, pad).items()}}
    simctl("launch", "--terminate-running-process", simulator, BUNDLE, *launch_arguments(locale), env=environment, check=True)
    time.sleep(settle)


def work(simulator, arguments, jobs, problems):
    """Takes languages off the list until none is left. The first launch is slow and shows a way back to the app before
    it, so it is not photographed."""
    try:
        prepare(simulator, arguments.app, arguments.pad)
        show(simulator, "en-US", "dashboard", arguments.files, 8, arguments.pad)
        while True:
            locale = jobs.get_nowait()
            folder = os.path.join(arguments.out, locale)
            os.makedirs(folder, exist_ok=True)
            if arguments.pad:
                speak(simulator, locale)
                show(simulator, locale, "dashboard", arguments.files, 5, arguments.pad)
            for screen in arguments.only or screens_of(locale, arguments.pad):
                show(simulator, locale, screen, arguments.files, arguments.settle, arguments.pad)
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
    parser.add_argument("--pad", action="store_true")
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
