#!/opt/homebrew/bin/python3
"""Compose Pay Day's iOS 27 search picture and product page header, one pair for each country.

On iOS 27 the search picture stands in search instead of the screenshots, so it says at one glance what the first
screenshot says: its headline over a sheet of paper and the phone. The sheet is the document people search for, or the
code of the file they want to read, and the phone shows the same kind. The header stands over the app's own name and
the screenshots, so it needs no words.

Usage: marketing/compose_creative.py RAW_DIR FILES LOCALE [LOCALE ...] [--out DIR]
RAW_DIR and FILES are those of compose_store_shots.py; a country whose first picture is a document also needs the
capture of that document's list (LISTS). The pair of en-US lands in store/creative/ and serves every language without
one of its own, the others in store/creative/<locale>/. tools/store/place_creative.py uploads and places them.
"""
import argparse
import json
import os
from concurrent.futures import ProcessPoolExecutor

from PIL import ImageDraw

from compose_store_shots import APP, INK, LEADING, ROOT, faces, framed, ground, paper, place

SEARCH = 3840, 2560
HEADER = 3840, 1646
SHARED = "en-US"
LISTS = {"receipt": "receipt-list", "quote": "quote-list", "invoice": "list"}
WORDS_WIDTH = 2400
WORDS_TOP = 372
WORDS_LARGEST = 316
DEVICES_TOP = 1168


def words_size(locale, lines):
    """The largest size at which both lines stay in the middle of the picture, where no device cuts them."""
    for size in range(WORDS_LARGEST, 150, -2):
        head, _ = faces(locale, size)
        if all(head.getlength(line) <= WORDS_WIDTH for line in lines):
            return size
    raise SystemExit(f"{locale}: a headline is too long for the search picture")


def search(locale, headline, sheet, phone):
    """The headline over the sheet and the phone. It starts below what a 21:9 cut takes from the top."""
    lines = headline.split("\n")
    size = words_size(locale, lines)
    head, _ = faces(locale, size)
    canvas = ground(SEARCH, [700, 1300, 3140, 2900])
    draw, y = ImageDraw.Draw(canvas), WORDS_TOP
    for line in lines:
        draw.text((SEARCH[0] / 2, y), line, font=head, fill=INK, anchor="ma")
        y += round(size * LEADING)
    place(canvas, sheet, 1500, DEVICES_TOP, 46, 0.42, center=1210)
    place(canvas, phone, 1240, DEVICES_TOP + 60, 70, 0.6, center=2610)
    return canvas.convert("RGB")


def header(sheet, phone):
    """The sheet and the phone alone."""
    canvas = ground(HEADER, [600, 300, 3240, 2000])
    place(canvas, sheet, 1560, 210, 46, 0.42, center=1190)
    place(canvas, phone, 1240, 270, 70, 0.6, center=2620)
    return canvas.convert("RGB")


def compose(raw, files, out, locale):
    with open(os.path.join(ROOT, "captions", f"{locale}.json"), encoding="utf8") as file:
        first = next(iter(json.load(file).values()))
    captures = os.path.join(raw, locale)
    sheet = paper(first, captures, os.path.join(files, locale))
    phone = framed(os.path.join(captures, LISTS.get(first.get("page"), first["screen"]) + ".png"))
    folder, name = (out, "") if locale == SHARED else (os.path.join(out, locale), f"{locale}-")
    os.makedirs(folder, exist_ok=True)
    for kind, size, picture in (("search", SEARCH, search(locale, first["headline"], sheet, phone)),
                                ("header", HEADER, header(sheet, phone))):
        picture.save(os.path.join(folder, f"{kind}-{name}{size[0]}x{size[1]}.png"), optimize=True)
    return locale


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("raw")
    parser.add_argument("files")
    parser.add_argument("locales", nargs="+", metavar="locale")
    parser.add_argument("--out", default=os.path.join(APP, "store", "creative"))
    arguments = parser.parse_args()
    with ProcessPoolExecutor(6) as pool:
        jobs = [pool.submit(compose, arguments.raw, arguments.files, arguments.out, locale) for locale in arguments.locales]
        for job in jobs:
            print(job.result())


if __name__ == "__main__":
    main()
