# Pay Day — Store playbook

App Store Connect and release mechanics for Pay Day. Read
`~/.config/midgar/OPERATIONS.md` first; this file is the per-app specifics.
The decided launch metadata/pricing/copy lives in `docs/launch-spec.md`.

## 0. Baseline / identity

- Bundle `com.guitaripod.payday` (registered, id `AL4DRY5YYV`, SIWA enabled). App Store id `6779927672`;
  app shell created in ASC web UI (Apple forbids app-record CREATE via API). Vendor `93803823`.
- mako tenant `payday` (credit packs + capability costs seeded per launch-spec credit costing).

## Gates (evaluated weekly by /revenue-ops)

Benchmarks to beat (RevenueCat/Adapty 2026; B2B-tool buyers run higher WTP than consumer):
download→trial ~7% · trial→paid ≥35% · ~82% buy the defaulted (annual) plan.

- **Day 30**: ≥300 downloads AND ≥5 trial starts → hold course. <50 downloads = visibility problem →
  iterate ASO (subtitle/keywords/screenshot 1 = the compliance hero) before any product work. This is
  an ASO bet. The German e-invoice wedge of 1.4.0 did not pull; 1.5.0 re-cut the listing per country
  (`docs/aso-2026-12.md`, judged 2027-01-31).
- **Day 60**: trial→paid ≥35% → press: annual win-back + push recurring invoices; watch XRechnung
  exports per Pro user (the B2B value signal). <20% → lengthen trial to 14 days before prices.
- **Day 90**: proceeds ≥€150/mo → experiment cadence, **localization first** (EU app: DE/FR/FI/NL
  listings are the top win lever). Proceeds ≈0 with healthy funnel top → fix positioning, not pricing.
  **Never ship features to fix a funnel.**
- Standing: reply to every review within 48h; append `docs/metrics.csv` weekly; one decision/episode.

## Store metadata is canonical in `store/metadata/`

`store/metadata/ios/app-info/<locale>.json` (name, subtitle) and
`store/metadata/ios/version/<version>/<locale>.json` are the source of truth for every listing field,
compared and pushed with `midgar listing pay-day --train ios --version <v> [--apply]`.
`docs/asc-metadata.json` and the copy blocks in `docs/launch-spec.md` are historical.
Always keep an **en-GB** localization: Apple indexes English (U.K.) in every EU storefront, so it is a
second keyword set for BE/FR/DE/NL/FI (see `docs/aso-2026-09.md`), and es-MX, which all of Latin
America sees and the US also indexes.

## Screenshots

Every country has a business, a client, prices and files of its own, so nothing is translated onto
another country's picture. From a Debug simulator build (`scripts/ios-build.sh`, iOS 27.1 SDK or later):

1. `tools/demo/make_files.py FILES` writes what a country's people are sent: an e-invoice, a signed
   contract, an e-mail with attachments, an order in XML.
2. `tools/demo/capture_store_raws.py APP FILES RAW --on UDID…` photographs the screens on 6.9-inch
   simulators. Add `--only receipt-list` (en-US, ja), `quote-list` or `list` for the search picture.
3. `marketing/compose_store_shots.py RAW FILES LOCALE…` frames and captions them into
   `store/shots/iphone/`. Words, order and screens are in `marketing/captions/<locale>.json`.
4. For iPad, run steps 2 and 3 with `--pad` on 13-inch iPad simulators set to Full Screen Apps. The iPad is put
   in each country's language, because its status bar writes the date out. The panels have the words of
   `captions/`, on one line, plus the overview of `marketing/ipad-overview.json` as the second picture, and go to
   `store/shots/ipad/`.
5. `tools/demo/capture_duo_raws.py APP WORK --files FILES --on UDID…` takes the ten iPhone Duo pictures per
   language into `store/shots/duo/`, unframed.
6. `marketing/compose_creative.py RAW FILES LOCALE…` makes the iOS 27 search picture and header per
   country into `store/creative/`, and `tools/store/place_creative.py` puts them on the version.

en-CA and en-AU have no pictures of their own and show those of en-US.

## ASO (named after what each country searches for, since 1.5.0)

- The name opens with the searched phrase of its country: a receipt, a quote, or the file people
  cannot open. Which phrase where, and why, is in `docs/aso-2026-12.md`. "Pay Day" stands under the
  icon and in every description, and the review notes explain the difference (App Review 2.3.8).
- Pictures lead with that same thing. A promise in a caption, a name or a keyword has to be true in
  the app of that country before it is written.
- Never in a text: "no watermark" (free pages carry the app's line), a trial, sending over a network,
  "any file", a price, a brand of someone else.

## Monetization

Plans, packs, prices and the store engine: `CLAUDE.md`, "Commerce engine". RevenueCat left the app in
the P2.09 move. Since 1.6.0 Pro is also sold once, for good, and the paywall leads with that (D76).

## App Review gates

- **iPad:** a universal app cannot take iPad support back once a version with it is on sale.
- **4.3 spam:** no other invoice maker also opens P7M, EML and e-invoice files; the review notes walk
  through both halves.
- **3.1.1 IAP:** all unlocks are StoreKit; no external purchase links.
- **2.1 completeness:** first launch seeds a configured business, two clients, and two worked
  invoices (`DemoSeeder`) so a reviewer sees real output and can generate a PDF immediately.
- **5.1.1 data:** business/client data is on-device (GRDB). The worker only receives what the user
  explicitly sends (a VAT id to validate, a UBL to transmit). Privacy page:
  `https://mako.midgarcorp.cc/privacy/payday`. **China availability OFF.**

## Release (beta-macOS host → buildvm)

`buildvm build --dir ~/Dev/midgar/apps/pay-day --scheme PayDay --profile ~/.config/midgar/signing/PayDay_AppStore_2026.mobileprovision --env PAYDAY_BUNDLE_ID=com.guitaripod.payday --env PAYDAY_TEAM_ID=<team> --deploy-key ~/.config/midgar/signing/aicredits_deploy_key --archive-flags "-skipPackagePluginValidation -skipMacroValidation -scmProvider system" --build <YYYYMMDDHHMM> --marketing <version>`
then `asc review submit --app 6779927672 --version <version> --build-id <id> --confirm`.
`App/Secrets.swift` (gitignored) rides along in the rsync; `--marketing` drives
`CFBundleShortVersionString` because project.yml binds it to `MARKETING_VERSION`.

## Release

- Release with `midgar ship pay-day` (see `ops/runbooks/ship-parity.md`). It archives locally on a stable or point-beta macOS host and in the buildvm guest (stable macOS 27, Xcode 27.1) during a major macOS beta; the GitHub Actions release workflows were removed on 2026-10-23.
- Mint the provisioning profile via `POST /v1/profiles` (bundle `com.guitaripod.payday` + cert
  WXA29XJHK2). The app uses Sign in with Apple → enable APPLE_ID_AUTH on the bundle id first.

## Spikes

1. **PDF/A-3 Factur-X validation — DONE (2026-06-13).** `FacturXEmbedder` output passes
   Mustangproject: `Parsed PDF:valid XML:valid`, PDF/A-3b + EN 16931. Repeatable via
   `scripts/validate-facturx.sh` (runs the hosted export test on a sim, validates with the bundled
   Mustang CLI). Re-run it after any change to `InvoicePDFRenderer` or `FacturXEmbedder`; it must stay
   green before shipping. Lone Mustang item `BR-DE-21` is a NOTICE (XRechnung CIUS identifier) — not
   an error for core EN 16931; the XRechnung export is checked by `scripts/einvoice-validate.sh` (KoSIT). Compliant Factur-X export is Pro-gated; free users get a
   clean visual PDF.
2. **Peppol access point — RETIRED in 1.4.0** (the app no longer sends; the worker serves 1.3.x).
   History: Sign up at recommand.eu (free tier:
   25 docs/mo, no setup fee) or e-invoice.be (~€0.18/send, no minimum). No OpenPeppol membership or
   certification needed to send via a reseller AP. Set `PEPPOL_API_KEY` + `PEPPOL_LEGAL_ENTITY_ID`
   (+ `PEPPOL_GATEWAY_BASE`) as worker secrets; `makePeppolGateway` switches off the stub once set.
   Per-send cost is metered to the user as credits.
3. **VIES reliability** — worker caches and degrades; VAT validation is always advisory, never blocks
   issuing.

## Known fast-follows (post-1.0, not blockers)

- Recurring invoices.
- A VoiceOver and Dynamic Type accessibility audit.
- Outlook's `.msg` and `winmail.dat` beside `.eml` (`docs/aso-2026-12.md`).
