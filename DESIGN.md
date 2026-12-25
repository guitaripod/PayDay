# Pay Day — Design

Authoritative architecture for **Pay Day**, a native UIKit iOS app with two halves. It **writes
receipts, estimates and invoices** for a small business in any country, on that country's page, and it
**opens the files a business is sent** and a phone cannot read: e-invoices, signed files (P7M),
e-mails (EML), any other XML. In Europe Pro turns the same page into a **ZUGFeRD hybrid e-invoice**
(a PDF/A-3 carrying embedded EN 16931 CII XML) and exports **XRechnung 3.0** files, both checked
against the official rules before they leave.

## Why every country, and why files (1.5.0, 2026-12-22)

1.4.0 aimed at Germany's mandate, and the searches around it turned out to be small: the apps that
lead them gain next to no ratings, whatever their place. The searches people really make are for the
plain document, a receipt in the US and Japan, a quote in Brazil, Mexico and Korea, and for a file
that will not open, P7M in Italy, KSeF XML in Poland, EML everywhere (`docs/aso-2026-12.md` has the
numbers). An app can only be named after what it is, so 1.5.0 made both true first: sellers in every
country with their own currency, tax words, numbers and page, receipts beside estimates and invoices,
and a reader that turns any of those files into a page and says who signed it and whether it changed.

Reading is free without a limit because it is what brings people. Writing is free without a limit
too, with the person's logo. Pro is what a business wants once it uses the page: its signature or
seal, no line that names the app, and in Europe the e-invoice inside the PDF.

## Why Germany first (1.4.0, 2026-12-18)

Pay Day 1.0 to 1.3 led with Peppol delivery. A year of data said nobody paid: 36 first-time
downloads, 0% week-1 retention, fewer than a dozen paywall views and no Peppol send logged. Belgium,
the one live Peppol market, has free tools that send and receive (Accountable, Odoo), Pay Day could
not receive, and every send went out under one shared sender identity. So 1.4.0 drops Peppol from
the app and aims at the largest EN 16931 market that needs no network: Germany, where every business
must receive e-invoices since 2025 and issue them from 2027 (turnover above €800k) and 2028
(everyone). ZUGFeRD and XRechnung need no access point, and the same EN 16931 CII is Factur-X in
France and the format ViDA requires for cross-border invoices from 2030.

## Status

Shipped. **PayDayCore (the EN 16931 CII writer for ZUGFeRD and XRechnung, the validator, the VAT
engine, and the readers for e-invoices, signed files and e-mails) is the differentiated, fully
unit-tested core and builds on Linux/macOS via `swift build`.**
`scripts/einvoice-validate.sh` runs every German sample through KoSIT with the XRechnung 3.0
configuration and fails unless the app and KoSIT agree on each; `scripts/validate-facturx.sh` checks
the embedded PDF with Mustang. The worker's Peppol routes stay only for 1.3.x installs.

## Product shape

- **One operator.** A freelancer or contractor writes estimates, invoices and receipts, tracks what is
  paid, and shares them as a PDF or a picture; and opens what suppliers and clients send. No
  marketplace, no network, no licensed data.
- **Free is the whole job:** documents and clients without a limit, the logo, every currency, the full
  tax engine, each country's essentials on the page (Steuernummer, date of supply and § 19 UStG in
  Germany, the registration number in Japan, a Pix code in Brazil), VIES checks, and every received
  file opened, with its signers and its findings.
- **Pro (subscription):** the signature or seal, a page without the line that names Pay Day, and in
  Europe **ZUGFeRD** PDF/A-3 hybrids and **XRechnung** export.
- **Credits (consumable, metered via mako)** cover each **AI action**: photo/receipt → drafted line
  items, natural-language → invoice, and tone-adjustable payment-reminder drafting.

## Architecture (the seam)

```
                         ┌──────────────────────────────────────────┐
                         │ PayDayCore  (platform-agnostic, Swift 6)    │
   pure value types  ←→  │  Money · Currency · Invoice · Party        │
   no UIKit/PDFKit       │  TaxEngine (EN 16931 VAT categories)       │
   builds on Linux       │  RegionalDefaults  (a country's page)      │
                         │  CIIInvoiceWriter  (ZUGFeRD / XRechnung)   │
                         │  InvoiceValidator  (BR-*, BR-DE-* rules)   │
                         │  EInvoiceReader · SignedFile · MailMessage │
                         │  NumberSequence · GRDB record structs      │
                         │  Sendable protocols (AsyncStream surface)  │
                         └────────────────────┬───────────────────────┘
                                              │ depends on
                         ┌────────────────────┴───────────────────────┐
                         │ PayDay (app, programmatic UIKit, MVVM)       │
   @MainActor VM   ───→  │  DatabaseManager (GRDB) + Repositories       │
   PassthroughSubject    │  DesignSystem (tokens, glass, factories)     │
   at VM↔VC seam only    │  InvoicePDFRenderer → FacturXEmbedder        │
                         │  OpenedFile → FileEnvelope → EInvoiceFile    │
                         │  AICreditsManager (mako) · XRechnungExport   │
                         │  VCs: Dashboard·Invoices·Editor·Clients·     │
                         │       Received·Preview·Settings·Paywall      │
                         └────────────────────┬───────────────────────┘
                                              │ HTTPS (authed)
            ┌─────────────────────────────────┴─────────────────────────┐
            │ services/pay-day = payday-worker (Hono, Cloudflare)         │
            │  SIWA → app JWT (sync identity)                             │
            │  /v1/vat/validate   → EU VIES SOAP bridge                   │
            │  /v1/fx/rates       → ECB reference rates (cached)          │
            │  /v1/peppol/*       → 1.3.x installs only, retired later    │
            └─────────────────────────────────────────────────────────────┘
                                              │
            mako.midgarcorp.cc (shared AI-credits backend, AICredits SPM) ──┘
            credits wallet · purchase validation · AI capability run
```

The VM↔VC contract is identical to Psybeam/DreamEater: the `@MainActor` view model holds its
domain state and republishes changes to the view controller via its own
`PassthroughSubject<T, Never>` (never `@Published`); the VC subscribes in `viewDidLoad`, stores
`Set<AnyCancellable>`, and `.receive(on: DispatchQueue.main)`. Repositories are an `actor` over the
GRDB `DatabaseQueue`; the VM consumes their `async` reads/writes from a `Task`.

## Data model (GRDB, on-device; structs in PayDayCore)

- `Business` — the user's own company (seller): legal name, address, VAT id, Steuernummer (BT-32),
  contact person, email and phone, IBAN/BIC, Kleinunternehmer flag (§ 19 UStG), logo, default
  currency, payment terms, invoice/estimate number sequences. One row (the operator).
- `Client` — buyer parties: legal name, contact, address, VAT id, country, and a default buyer
  reference (Leitweg-ID for public buyers, BT-10) copied onto new invoices.
- `Document` — the invoice, estimate or receipt: type (`invoice` / `estimate` / `credit_note` /
  `receipt`), number,
  issue date, date of supply (BT-72, defaults to the issue date), due date, buyer reference, currency, status (`draft`/`sent`/`viewed`/`paid`/`overdue`/`void`),
  client reference, notes, payment terms, accent color, and a denormalized totals snapshot.
- `LineItem` — name, description, quantity, unit, unit price, discount, VAT category + rate, and a
  computed net. Ordered within a document.
- `Payment` — recorded settlements against a document (amount, date, method) for partial-payment
  tracking.
- `NumberSequence` — per-type monotonic counters with a format template (e.g. `INV-{YYYY}-{seq:04}`).

Migrations: `DatabaseMigrator.registerMigration("v1")`, never edited after release. Money is stored
as **integer minor units** (cents) + ISO-4217 currency code — never `Double` columns.

## EN 16931: ZUGFeRD and XRechnung (the differentiator)

- **CIIInvoiceWriter** emits UN/CEFACT **Cross-Industry Invoice** (CII, D16B) XML conforming to the
  **EN 16931** semantic model — the `urn:cen.eu:en16931:2017` guideline id, the
  `urn:factur-x.eu:1p0:basic` / `…:en16931` profile, all mandatory **BT-** business terms, the
  `ApplicableHeaderTradeSettlement` VAT breakdown, and the monetary summation. This is the file
  embedded in the hybrid PDF. With the `xrechnung` profile it writes **XRechnung 3.0 CII**
  (`urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0`), which is only ever
  exported as a file, never embedded.
- **FacturXEmbedder** (app layer, Core Graphics/PDFKit) wraps the rendered visual PDF as **PDF/A-3**
  with the CII XML embedded as an **associated file** (`AFRelationship /Data`, name `factur-x.xml`)
  plus the required Factur-X **XMP** extension schema. The visual layout and the XML are generated
  from the same `Invoice` value, so they can never disagree.
- **InvoiceValidator** enforces the load-bearing EN 16931 business rules (BR-CO-10/13/15 monetary
  summation, BR-S/-Z/-E/-AE VAT-category rules, BR-CO-9 VAT-id format, exactly-one buyer/seller,
  reverse-charge and intra-community exemption notes) before any document can be marked compliant;
  with the `xrechnung` profile `XRechnungRules` adds the BR-DE rules and the PEPPOL-EN16931 rules
  the XRechnung configuration runs, under KoSIT's own ids. A rule the app and KoSIT disagree on
  fails `scripts/einvoice-validate.sh`.

## Monetization

- StoreKit 2 through **MidgarStore** (MidgarKit), with the Midgar ID as `appAccountToken`; RevenueCat left the app
  in the P2.09 move. Entitlement `pro`. Subscription group "Pay Day Pro": monthly
  €4.99, annual €39.99 (7-day trial). (Lifetime was cut before 1.0 — an unreachable IAP is an App Review risk; the paywall sells annual + monthly only.) Since 1.6.0 (D76) the prices are $0.99 and $4.99, and `pro.once` sells Pro for good at $9.99.
- Credits packs (consumable IAP) sold through **MidgarCredits** and validated server-side by mako from the signed
  transaction (`/v1/credits/purchase/validate`, product↔pack bound). AI action = N credits. Free tier never needs credits for local PDF export.

## App Review gates

- **4.3 (spam):** the invoice-maker category is crowded. What sets Pay Day apart is that it also reads
  what others send (P7M, EML, e-invoices), and the review notes walk through both halves.
- **3.1.1 / IAP:** all unlocks are StoreKit IAP; no external purchase links in-app.
- **5.1.1 (data):** business/client data is on-device (GRDB); the worker only sees what the user
  explicitly sends (a VAT id to validate). Privacy page at
  `https://mako.midgarcorp.cc/privacy/payday`. **China availability OFF** (no metadata AI-string risk).
- **2.1 (completeness):** a first launch holds one example document and client, and the welcome screen
  opens an example of a received invoice, so reviewers see output immediately.

## Spikes (gate the build)

1. **PDF/A-3 + embedded associated file on iOS.** Can we attach `factur-x.xml` with
   `AFRelationship` and emit valid Factur-X XMP using `UIGraphicsPDFRenderer` + CGPDF, or do we need
   a minimal PDF post-processor? (Validate output against the Mustangproject / FNFE validator.)
2. **VIES reliability.** The EU VIES endpoint is flaky; confirm the worker caches and degrades
   (validation is advisory, never blocks issuing an invoice).
