# Pay Day 1.4.0: Germany first

Decided 2026-12-18 ("Complete the task", after the read in DESIGN.md "Why Germany"). 1.4.0 drops Peppol from the app and sells ZUGFeRD and XRechnung for Germany's mandate. Follows `aso-2026-12.md`, whose de-DE rename ships unchanged; only the de-DE subtitle moves from "ZUGFeRD, Factur-X & Peppol" to "XRechnung & ZUGFeRD erstellen", now that the app writes XRechnung.

## Baseline (2026-11-19 to 12-18, from aso-2026-12.md and Libra)

| Metric | Value |
|---|---|
| Search impressions, page views, first-time downloads (30 days) | 798, 28, 3 |
| First-time downloads (12 months) | 36 |
| Week-1 and week-4 retention | 0 %, 0 % |
| Paywall views (12 months) | under 12 |
| Peppol sends logged | 0 |

## Targets (judge 2027-02-28, about eight weeks after 1.4.0 is live)

| Metric | Now | Target |
|---|---|---|
| First-time downloads per 30 days | 3 | 15, at least half from DE |
| German probed terms on the first page (`aso-terms.txt`) | 0 of 8 | 3, including `xrechnung` |
| Paywall views per 30 days | about 1 | 15 |
| Pro starts (trial or paid) per 30 days | 0 | 2 |

If downloads move but the paywall does not, the XRechnung button is not being reached: check where German users stop before touching prices.

## Staged in the repo, applied with the release

- Version metadata, 17 locales: `store/metadata/ios/version/1.4.0/` (description in the first person, keywords, promotional text, What's New). Names and subtitles: `store/metadata/ios/app-info/`.
- iPhone 6.9-inch panels, 17 locales, German market in every language: `store/shots/iphone/` (raw in `marketing/appstore/raw/`, captions in `marketing/captions/`).
- iPhone Duo sets, ten per locale, 17 locales: `store/shots/duo/`.
- Header and Search Results creative: `store/creative/` (spec `store/creative.json`), placed on every localization of 1.4.0 with `place_creative.py` on 2026-12-18 so it rides the version into review. The 1.3.2 Peppol pair never went live.
- Review notes: `store/review-notes-1.4.0.txt`.
- Subscription descriptions without Peppol: `store/products.json`.
- Landing page copy: `store/landing-1.4.0.json`, copied over `web/midgarcorp/src/data/landing/payday.json` on release day.
- Privacy policy and terms are already live and true for both versions ("versions before 1.4.0" for Peppol). The App Privacy label keeps its Peppol rows until the worker's Peppol routes close (`store/privacy-label.md`).

## Release day, once 1.3.2 has cleared review and the founder gives the word

1. Build 1.4.0 (`MARKETING_VERSION` 1.4.0) and upload; create the 1.4.0 version, attach the build.
2. Push metadata, What's New and review notes (`asc review details-update`), and read them back.
3. Upload the 6.9-inch panels and the Duo sets per locale with `--replace --confirm`; check ten Duo and five iPhone shots per locale.
4. `tools/store/place_creative.py 6779927672 <version id> store/creative --apply` while the version is still unapproved, so the pair goes to App Review with it.
5. Apply `store/products.json` descriptions.
6. Copy the landing copy into `web/midgarcorp`, and change the Pay Day tagline in `packages/MidgarKit/worker/catalog.json` and `Sources/MidgarPortal/Resources/catalog.fallback.json` to "E-invoices for Germany: ZUGFeRD and XRechnung."
7. Submit for review.
