#!/opt/homebrew/bin/python3
"""Compose Pay Day's App Store screenshots from raw simulator captures.

Usage: marketing/compose_store_shots.py RAW_DIR FILES LOCALE [LOCALE ...] [--pad] [--out DIR]

RAW_DIR holds <locale>/<screen>.png from tools/demo/capture_store_raws.py and FILES what tools/demo/make_files.py wrote.
The panels of a language, their order and their words are in marketing/captions/<locale>.json: a key such as 02-quote
names the picture and its place and `screen` the capture inside the phone. A panel may let a sheet of paper rise out of
the phone: `page` is the capture whose document that is, `source` the file whose code it shows. The phone is framed with
the `frames` CLI. Output goes to store/shots/iphone/<locale>/NN-name.png, 8-bit RGB with no alpha.

--pad makes the 13-inch iPad's landscape panels from captures taken with --pad: the same words on one line, the iPad
below them, and the overview of marketing/ipad-overview.json as the second picture. They go to store/shots/ipad.
"""
import argparse
import glob
import json
import os
import re
import subprocess
import tempfile
from concurrent.futures import ProcessPoolExecutor

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(ROOT)
FRAMES = os.path.expanduser("~/.local/bin/frames")

SIZE = WIDTH, HEIGHT = 1320, 2868
MARGIN = 78
TOP = 150
HEADLINE = 156
HEADLINE_SMALLEST = 112
KICKER = 54
LEADING = 1.12
PAD_SIZE = 2752, 2064
PAD_MARGIN = 150
PAD_DEVICE = 2330
PAD_TOP = 486
UNSPACED = ("ja", "zh-Hans", "zh-Hant")
GROUND = ((255, 252, 245), (250, 226, 168))
GLOW = (246, 178, 44)
ACCENT = (150, 92, 0)
INK = (28, 31, 40)
CODE = (92, 97, 112)
TAG = (152, 158, 174)
SHADOW = (70, 44, 0)
SANS = "/System/Library/Fonts/SFNS.ttf"
MONO = "/System/Library/Fonts/SFNSMono.ttf"


def system_asset_font(name):
    """A font macOS keeps as a preinstalled asset, in a folder whose name changes between releases."""
    found = sorted(glob.glob(f"/System/Library/AssetsV2/PreinstalledAssetsV2/InstallWithOs/*/*/AssetData/{name}"))
    if not found:
        raise SystemExit(f"{name} is not on this Mac")
    return found[0]


def variable(path, size, weight):
    face = ImageFont.truetype(path, size)
    face.set_variation_by_name(weight)
    return face


def faces(locale, headline_size):
    """The headline and kicker fonts: the script's own heavy face, or SF Pro Heavy and Semibold."""
    hiragino = "/System/Library/Fonts/ヒラギノ角ゴシック {}.ttc"
    gothic = "/System/Library/Fonts/AppleSDGothicNeo.ttc"
    own = {
        "ja": lambda: ((hiragino.format("W8"), 0), (hiragino.format("W6"), 0)),
        "ko": lambda: ((gothic, 16), (gothic, 6)),
        "zh-Hans": lambda: ((system_asset_font("Lantinghei.ttc"), 2), (system_asset_font("Lantinghei.ttc"), 0)),
        "zh-Hant": lambda: ((system_asset_font("Lantinghei.ttc"), 5), (system_asset_font("Lantinghei.ttc"), 3)),
    }
    if locale in own:
        (head, head_index), (kick, kick_index) = own[locale]()
        return ImageFont.truetype(head, headline_size, index=head_index), ImageFont.truetype(kick, KICKER, index=kick_index)
    return variable(SANS, headline_size, "Heavy"), variable(SANS, KICKER, "Semibold")


def headline_size(locale, captions):
    """The largest size at which every headline of a language stays inside the margins, so its panels look alike."""
    for size in range(HEADLINE, HEADLINE_SMALLEST - 1, -2):
        head, _ = faces(locale, size)
        if all(head.getlength(line) <= WIDTH - 2 * MARGIN for caption in captions for line in caption["headline"].split("\n")):
            return size
    longest = max((line for caption in captions for line in caption["headline"].split("\n")), key=faces(locale, HEADLINE)[0].getlength)
    raise SystemExit(f"{locale}: a headline is too long: {longest}")


def kicker_size(locale, kicker):
    """The kicker's own size, a little smaller when a long line needs it."""
    _, kick = faces(locale, HEADLINE)
    for size in range(KICKER, KICKER - 11, -1):
        smaller = kick.font_variant(size=size)
        if locale not in ("ja", "ko", "zh-Hans", "zh-Hant"):
            smaller.set_variation_by_name("Semibold")
        if smaller.getlength(kicker) <= WIDTH - 2 * MARGIN + 40:
            return smaller
    raise SystemExit(f"{locale}: a kicker is too long: {kicker}")


def ground(size, glowing):
    """Cream running into gold, with a glow behind the devices in the box `glowing`."""
    width, height = size
    canvas = Image.new("RGB", size)
    draw = ImageDraw.Draw(canvas)
    for y in range(height):
        share = y / (height - 1)
        draw.line([(0, y), (width, y)], fill=tuple(round(a + (b - a) * share) for a, b in zip(*GROUND)))
    glow = Image.new("L", size, 0)
    ImageDraw.Draw(glow).ellipse(glowing, fill=120)
    return Image.composite(Image.new("RGB", size, GLOW), canvas, glow.filter(ImageFilter.GaussianBlur(230))).convert("RGBA")


def framed(path):
    """The capture inside its device, cut to the device's own edges."""
    with tempfile.TemporaryDirectory() as folder:
        done = subprocess.run(["/usr/bin/python3", FRAMES, "--json", "-c", "Silver", "-o", folder, path],
                              capture_output=True, text=True, check=True)
        picture = Image.open(json.loads(done.stdout)["output"]).convert("RGBA")
    return picture.crop(picture.getbbox())


def longest_run(rows):
    """First and last index of the longest unbroken stretch of true values."""
    best = start = None
    for index, value in enumerate([*rows, False]):
        if value and start is None:
            start = index
        elif not value and start is not None:
            if best is None or index - start > best[1] - best[0] + 1:
                best = start, index - 1
            start = None
    if best is None:
        raise SystemExit("no page in this capture")
    return best


def document(path):
    """The white page out of a capture of the preview screen: the tallest block of rows that are white at their left end,
    which leaves out the white strip above the page that says what the file carries."""
    picture = Image.open(path).convert("RGB")
    white = ImageChops.difference(picture, Image.new("RGB", picture.size, "white")).convert("L").point(lambda level: 255 if level < 3 else 0)
    edge = white.crop((14, 0, 26, picture.height)).resize((1, picture.height), Image.Resampling.BOX)
    top, bottom = longest_run([edge.getpixel((0, y)) > 250 for y in range(picture.height)])
    middle = white.crop((0, top + 20, picture.width, top + 40)).resize((picture.width, 1), Image.Resampling.BOX)
    columns = [x for x in range(picture.width) if middle.getpixel((x, 0)) > 250]
    return picture.crop((columns[0], top, columns[-1] + 1, bottom + 1)).convert("RGBA")


def code_page(path):
    """The first lines of a file as a printed sheet: its name on top, its code below, cut off at the right edge."""
    page = Image.new("RGBA", (1300, 1838), "white")
    draw = ImageDraw.Draw(page)
    draw.text((70, 62), os.path.basename(path), font=variable(SANS, 46, "Bold"), fill=INK)
    draw.line([(70, 142), (1230, 142)], fill=(232, 180, 60), width=4)
    mono = variable(MONO, 31, "Regular")
    with open(path, encoding="utf8", errors="replace") as file:
        lines = [line.rstrip("\r\n") for line in file]
    for number, line in enumerate(lines[:36]):
        x = 70
        for piece in re.findall(r"<[^>]*>?|[^<]+", line):
            draw.text((x, 176 + number * 45), piece, font=mono, fill=TAG if piece.startswith("<") else CODE)
            x += mono.getlength(piece)
    ImageDraw.Draw(page).rectangle([1240, 160, 1300, 1838], fill="white")
    return page


def place(canvas, picture, width, top, blur, strength, center=None):
    """Sets a picture around `center`, or the middle of the canvas, `width` wide, over a soft shadow; what is below the
    edge is cut."""
    scaled = picture.resize((width, round(picture.height * width / picture.width)), Image.Resampling.LANCZOS)
    left = (center or canvas.width // 2) - width // 2
    mask = Image.new("L", canvas.size, 0)
    mask.paste(scaled.getchannel("A"), (left, top + 26))
    shadow = Image.new("RGBA", canvas.size, SHADOW + (0,))
    shadow.putalpha(mask.filter(ImageFilter.GaussianBlur(blur)).point(lambda level: int(level * strength)))
    canvas.alpha_composite(shadow)
    canvas.alpha_composite(scaled.crop((0, 0, width, min(scaled.height, canvas.height - top))), (left, top))


def paper(caption, raw, files):
    """The sheet that rises out of the phone on this panel, or nothing."""
    if "page" in caption:
        return document(os.path.join(raw, caption["page"] + ".png"))
    if "source" in caption:
        with open(os.path.join(files, "names.json"), encoding="utf8") as names:
            return code_page(os.path.join(files, json.load(names)[caption["source"]]))
    return None


def panel(raw, files, locale, caption, size):
    """One picture: words on top, the phone below, and behind it the sheet of paper if there is one."""
    head, _ = faces(locale, size)
    kick = kicker_size(locale, caption["kicker"])
    canvas = ground(SIZE, [-80, 1000, WIDTH + 80, 2700])
    draw = ImageDraw.Draw(canvas)
    y = TOP
    for line in caption["headline"].split("\n"):
        draw.text((WIDTH / 2, y), line, font=head, fill=INK, anchor="ma")
        y += round(size * LEADING)
    draw.text((WIDTH / 2, y + 34), caption["kicker"], font=kick, fill=ACCENT, anchor="ma")
    top = y + 34 + round(KICKER * 1.3) + 66
    phone = framed(os.path.join(raw, caption["screen"] + ".png"))
    sheet = paper(caption, raw, files)
    if sheet:
        place(canvas, sheet, 1090, top, 34, 0.42)
        place(canvas, phone, 1140, top + 1140, 60, 0.6)
    else:
        place(canvas, phone, 1168, top, 42, 0.4)
    return canvas.convert("RGB")


def on_one_line(locale, headline):
    """A headline broken over two lines for a phone, as the one line an iPad has room for. Chinese puts a space only
    beside Latin letters, and a compound broken at its hyphen closes up again."""
    first, *rest = headline.split("\n")
    for line in rest:
        beside_latin = first[-1].isascii() or line[0].isascii()
        spaced = not first.endswith("-") and (locale not in UNSPACED or (locale != "ja" and beside_latin))
        first += (" " if spaced else "") + line
    return first


def pad_captions(locale, captions):
    """The iPad's panels in order: the language's first, then the overview, then its others."""
    with open(os.path.join(ROOT, "ipad-overview.json"), encoding="utf8") as file:
        overview = json.load(file)[locale]
    (first, opening), *others = captions.items()
    ordered = [(first[3:], opening), ("overview", overview), *((key[3:], caption) for key, caption in others)]
    return {f"{number:02}-{name}": {**caption, "headline": on_one_line(locale, caption["headline"])}
            for number, (name, caption) in enumerate(ordered, 1)}


def pad_font_sizes(locale, captions):
    """The largest headline and kicker at which every line of a language stays inside the iPad panel's margins."""
    def largest(sizes, face, words):
        for size in sizes:
            if all(face(size).getlength(line) <= PAD_SIZE[0] - 2 * PAD_MARGIN for line in words):
                return size
        raise SystemExit(f"{locale}: a line is too long: {max(words, key=face(sizes[-1]).getlength)}")

    head = largest(range(176, 119, -2), lambda size: faces(locale, size)[0], [caption["headline"] for caption in captions])
    return head, largest(range(76, 59, -2), lambda size: kicker_face(locale, size), [caption["kicker"] for caption in captions])


def kicker_face(locale, size):
    face = faces(locale, HEADLINE)[1].font_variant(size=size)
    if locale not in ("ja", "ko", "zh-Hans", "zh-Hant"):
        face.set_variation_by_name("Semibold")
    return face


def pad_panel(raw, locale, caption, sizes):
    """One iPad picture: a line of words on top, a smaller one under it, and the iPad running off the lower edge."""
    head, kick = sizes
    canvas = ground(PAD_SIZE, [200, 500, PAD_SIZE[0] - 200, 2000])
    draw = ImageDraw.Draw(canvas)
    baseline = 114 + round(head * 0.96)
    draw.text((PAD_SIZE[0] / 2, baseline), caption["headline"], font=faces(locale, head)[0], fill=INK, anchor="ms")
    draw.text((PAD_SIZE[0] / 2, baseline + round(head * (0.36 if locale.startswith("zh") else 0.3)) + kick), caption["kicker"], font=kicker_face(locale, kick), fill=ACCENT, anchor="ms")
    place(canvas, framed(os.path.join(raw, caption["screen"] + ".png")), PAD_DEVICE, PAD_TOP, 54, 0.45)
    return canvas.convert("RGB")


def compose_pad(raw, _, out, locale):
    with open(os.path.join(ROOT, "captions", f"{locale}.json"), encoding="utf8") as file:
        captions = pad_captions(locale, json.load(file))
    sizes = pad_font_sizes(locale, captions.values())
    save(os.path.join(out, locale), {key: pad_panel(os.path.join(raw, locale), locale, caption, sizes) for key, caption in captions.items()})
    return f"{locale}: {len(captions)} at {sizes}"


def save(folder, pictures):
    """Writes a language's panels in place of the ones before."""
    os.makedirs(folder, exist_ok=True)
    for old in glob.glob(os.path.join(folder, "*.png")):
        os.remove(old)
    for key, picture in pictures.items():
        picture.save(os.path.join(folder, f"{key}.png"), optimize=True)


def compose(raw, files, out, locale):
    with open(os.path.join(ROOT, "captions", f"{locale}.json"), encoding="utf8") as file:
        captions = json.load(file)
    size = headline_size(locale, captions.values())
    save(os.path.join(out, locale), {
        key: panel(os.path.join(raw, locale), os.path.join(files, locale), locale, caption, size) for key, caption in captions.items()})
    return f"{locale}: {len(captions)} at {size}"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("raw")
    parser.add_argument("files")
    parser.add_argument("locales", nargs="+", metavar="locale")
    parser.add_argument("--pad", action="store_true")
    parser.add_argument("--out")
    arguments = parser.parse_args()
    make = compose_pad if arguments.pad else compose
    out = arguments.out or os.path.join(APP, "store", "shots", "ipad" if arguments.pad else "iphone")
    with ProcessPoolExecutor(6) as pool:
        jobs = [pool.submit(make, arguments.raw, arguments.files, out, locale) for locale in arguments.locales]
        for job in jobs:
            print(job.result())


if __name__ == "__main__":
    main()
