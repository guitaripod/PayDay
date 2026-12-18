# Pay Day

Invoices and estimates for freelancers and small businesses on iPhone and iPad, built for Germany's e-invoicing mandate. Making and sending invoices is free. Pro adds the e-invoices the mandate requires: ZUGFeRD hybrid PDFs (PDF/A-3 with embedded EN 16931 XML, read as Factur-X in France) and XRechnung 3.0 files, both checked against the official rules.

## What it does

- Invoices and estimates with your logo, any currency and an EN 16931 VAT engine (reverse charge, exemptions, per-rate breakdown)
- EU VAT number checks against VIES and ECB exchange rates
- German invoices: Steuernummer, date of supply, Leitweg-ID or buyer reference, Kleinunternehmer (§ 19 UStG)
- Pro (monthly or annual): ZUGFeRD PDFs, XRechnung export, recurring invoices and branding
- Credit packs pay for AI drafting, on the person's Midgar ID wallet

## Layout

```
Core/PayDayCore/      Swift package, platform agnostic (builds and tests on Linux)
  Model/              Money, Currency, Invoice, Party, LineItem, VATCategory
  Tax/                TaxEngine: EN 16931 VAT breakdown and totals
  EInvoice/           CII writer (ZUGFeRD, XRechnung), InvoiceValidator, XRechnung rules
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
