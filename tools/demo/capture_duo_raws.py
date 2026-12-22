#!/usr/bin/env python3
"""Photographs Pay Day's ten iPhone Duo App Store pictures in every language.

A country's pictures tell the story its listing tells: where people search for a viewer they open with a received file,
where they search for a maker with the document it makes. tools/store/duo_raws.py does the work.

Usage: tools/demo/capture_duo_raws.py APP_PATH WORK --files FILES --on UDID [UDID ...] [--settle SECONDS] [LOCALE ...]
APP_PATH is a debug build for the simulator, made with the iOS 27.1 SDK or later, FILES the folder make_files.py wrote.
"""
import os
import sys

from markets import APP, BUNDLE, MARKETS, launch_arguments, variables

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(APP)), "tools", "store"))
import duo_raws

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
    plan, *screens = STORIES[locale]
    return duo_raws.numbered([(pose, screen.format(*screens)) for pose, screen in plan])


def story(arguments):
    return duo_raws.Story(
        app=APP, bundle=BUNDLE, locales=list(MARKETS), pictures=pictures, neutral="dashboard",
        launch=lambda screen, locale: (variables(screen, locale, arguments.files), launch_arguments(locale)))


if __name__ == "__main__":
    duo_raws.main(__doc__, story, files="the folder make_files.py wrote")
