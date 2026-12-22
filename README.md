# Pay Day

Receipts, estimates and invoices for small businesses in any country, on iPhone, and a reader for the files they are sent: e-invoices, signed P7M files, e-mails saved as EML and any other XML. Writing and reading are free. Pro adds a signature or seal, a page without the app's own line, and in Europe e-invoices: ZUGFeRD hybrid PDFs (PDF/A-3 with embedded EN 16931 XML, read as Factur-X in France) and XRechnung 3.0 files, both checked against the official rules.

## What it does

- Receipts, estimates and invoices with your logo, in your country's currency, tax words, business numbers and paper, with an EN 16931 VAT engine (reverse charge, exemptions, per-rate breakdown)
- One press turns an estimate into an invoice or a receipt; a deposit already paid is taken off
- Opens XRechnung, ZUGFeRD, Factur-X, Peppol, FatturaPA, KSeF and CFDI as a page, says whether the amounts add up and warns when a supplier's bank account is new
- Opens P7M files with their signers and whether they changed since, and EML files with their attachments
- EU VAT number checks against VIES and ECB exchange rates
- German invoices: Steuernummer, date of supply, Leitweg-ID or buyer reference, Kleinunternehmer (§ 19 UStG)
- Pro (monthly or annual): signature or seal, no line that names the app, ZUGFeRD PDFs and XRechnung export
- Credit packs pay for AI drafting, on the person's Midgar ID wallet

## Layout

```
Core/PayDayCore/      Swift package, platform agnostic (builds and tests on Linux)
  Model/              Money, Currency, Invoice, Party, LineItem, VATCategory
  Tax/                TaxEngine: EN 16931 VAT breakdown and totals
  EInvoice/           CII writer (ZUGFeRD, XRechnung), InvoiceValidator, XRechnung rules; Reading/ for received files
  Signature/ Mail/    signed files (CMS, CAdES) and e-mails
App/ Features/        programmatic UIKit app (XcodeGen, MVVM, GRDB), PDF renderer and Factur-X embedder
Resources/            string catalog, assets, privacy manifest
Tests/PayDayTests/    hosted iOS tests
```

The backend is `services/pay-day` in the Midgar monorepo, a Cloudflare Worker for VIES and exchange rates (its Peppol routes serve only 1.3.x installs). [DESIGN.md](DESIGN.md) has the architecture.

## Build and test

iOS 18 or later. MidgarKit and AICredits are local packages in the Midgar monorepo (`packages/`).

```
swift test --package-path Core/PayDayCore   # anywhere, no Xcode
scripts/setup.sh                            # once: .env.local, xcodegen, package resolve
scripts/ios-build.sh
scripts/ios-test.sh                         # core and hosted iOS tests
scripts/einvoice-validate.sh                # German samples against KoSIT and XRechnung 3.0
```
