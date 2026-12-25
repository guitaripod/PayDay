"""The markets Pay Day's store pictures are made for: listing locale, language, region, and the screens they show."""
import json
import os

APP = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BUNDLE = "com.guitaripod.payday"
MARKETS = {
    "en-US": ("en", "US"), "en-GB": ("en-GB", "GB"), "de-DE": ("de", "DE"), "fr-FR": ("fr", "FR"), "it": ("it", "IT"),
    "es-ES": ("es", "ES"), "es-MX": ("es-MX", "MX"), "pt-BR": ("pt-BR", "BR"), "nl-NL": ("nl", "NL"), "sv": ("sv", "SE"),
    "no": ("nb", "NO"), "da": ("da", "DK"), "fi": ("fi", "FI"), "pl": ("pl", "PL"), "ja": ("ja", "JP"), "ko": ("ko", "KR"),
    "zh-Hant": ("zh-Hant", "TW"), "zh-Hans": ("zh-Hans", "SG"),
}

SCREENS = {
    "receipt": {"PAYDAY_DEMO": "preview", "PAYDAY_DEMO_DOC": "0012"},
    "receipt-form": {"PAYDAY_DEMO": "editor", "PAYDAY_DEMO_DOC": "0012"},
    "quote": {"PAYDAY_DEMO": "preview", "PAYDAY_DEMO_DOC": "0018"},
    "quote-form": {"PAYDAY_DEMO": "editor", "PAYDAY_DEMO_DOC": "0018"},
    "invoice": {"PAYDAY_DEMO": "preview", "PAYDAY_DEMO_DOC": "0053"},
    "invoice-form": {"PAYDAY_DEMO": "editor", "PAYDAY_DEMO_DOC": "0053"},
    "business": {"PAYDAY_DEMO": "business"},
    "dashboard": {"PAYDAY_DEMO": "dashboard"},
    "list": {"PAYDAY_DEMO": "list", "PAYDAY_DEMO_KIND": "invoice"},
    "quote-list": {"PAYDAY_DEMO": "list", "PAYDAY_DEMO_KIND": "estimate"},
    "receipt-list": {"PAYDAY_DEMO": "list", "PAYDAY_DEMO_KIND": "receipt"},
    "received": {"PAYDAY_DEMO": "received", "PAYDAY_DEMO_DOC": "118"},
    "pay": {"PAYDAY_DEMO": "received", "PAYDAY_DEMO_DOC": "118", "PAYDAY_DEMO_SCROLL": "250"},
    "changed": {"PAYDAY_DEMO": "received", "PAYDAY_DEMO_DOC": "4602", "PAYDAY_DEMO_RECEIVED": "changed"},
    "mail": {"PAYDAY_DEMO": "received", "PAYDAY_DEMO_FILE": "mail"},
    "contract": {"PAYDAY_DEMO": "received", "PAYDAY_DEMO_FILE": "contract"},
    "signers": {"PAYDAY_DEMO": "received", "PAYDAY_DEMO_FILE": "contract", "PAYDAY_DEMO_SHEET": "signatures"},
    "order": {"PAYDAY_DEMO": "received", "PAYDAY_DEMO_FILE": "order"},
}

PAD_SCREENS = {
    "dashboard": SCREENS["dashboard"],
    "invoice": SCREENS["invoice-form"],
    "list": {"PAYDAY_DEMO": "gallery", "PAYDAY_DEMO_KIND": "invoice"},
}


def variables(screen, locale, files, pad=False):
    """The launch variables that show `screen`; a file is named by what it is and found in `files`, from make_files.py.
    On an iPad the form has its page beside it, and the list is a wall of pages."""
    chosen = {"PAYDAY_DEMO_APPEARANCE": "light", **SCREENS[screen]}
    if pad:
        chosen = {"PAYDAY_DEMO_APPEARANCE": "light", "PAYDAY_DEMO_POSED": "1", **PAD_SCREENS.get(screen, SCREENS[screen])}
    if "PAYDAY_DEMO_FILE" in chosen:
        folder = os.path.join(files, locale)
        with open(os.path.join(folder, "names.json"), encoding="utf8") as names:
            chosen["PAYDAY_DEMO_FILE"] = os.path.join(folder, json.load(names)[chosen["PAYDAY_DEMO_FILE"]])
    return chosen


def launch_arguments(locale):
    language, region = MARKETS[locale]
    return ["-AppleLanguages", f"({language})", "-AppleLocale", f"{language.split('-')[0]}_{region}"]


def screens_of(locale, pad=False):
    """Every capture the captions of a language ask for. An iPad needs no page of its own, and adds the overview."""
    with open(os.path.join(APP, "marketing", "captions", f"{locale}.json"), encoding="utf8") as file:
        captions = json.load(file)
    if pad:
        return ["dashboard", *sorted({caption["screen"] for caption in captions.values()})]
    return sorted({caption[place] for caption in captions.values() for place in ("screen", "page") if place in caption})
