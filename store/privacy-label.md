# Pay Day App Privacy label

Answers for App Store Connect, App Privacy section. Apple does not expose this section through the API; `store/app-privacy.json` holds the same rows and is applied with `asc web privacy plan`, `apply` and `publish` (ops/runbooks/submissions-and-review.md). It matches `PayDay/PrivacyInfo.xcprivacy` and the policy at https://midgarcorp.cc/legal/pay-day/privacy/ (source: `web/midgarcorp/src/content/legal/pay-day/privacy.html`, last updated 22 December 2026). The Privacy Policy URL on the app info (`store/metadata/ios/app-info/*.json`) and the policy and terms links in the descriptions (`store/metadata/ios/version/1.1.5/*.json`) move from the `mako.midgarcorp.cc` addresses to the midgarcorp.cc ones with this release; `midgar listing` pushes them and, under the `metadata_edit` policy, only with the founder at a terminal. The old addresses redirect to the new ones, because mako answers them with a 301.

## Top-level answers

- Do you or your third-party partners collect data from this app: Yes.
- Data used to track you: none. No data type is used for tracking. The app asks for no tracking permission and `NSPrivacyTracking` is false with no tracking domains.
- Privacy policy URL: https://midgarcorp.cc/legal/pay-day/privacy/

## Data types collected

| Data type (Apple) | Linked to the user | Used to track | Purpose | What it is in Pay Day |
| --- | --- | --- | --- | --- |
| Identifiers, User ID | Yes | No | App Functionality | The anonymous account key mako issues for the credit balance and Pro status, and the random Midgar ID, kept in iCloud Keychain and shared with Midgar's other apps on the person's devices. The Midgar ID goes to `api.midgarcorp.cc` (the identity service), rides on mako calls so mako can link it to the account, and authorizes the portal's "Your Midgar" panel. (New with this release.) |
| Identifiers, Device ID | Yes | No | App Functionality | The app reads no advertising identifier and no vendor identifier. The first mako account is created with a DeviceCheck token that mako checks with Apple, which answers only yes or no; the app also keeps a random per-install id in the Keychain. MidgarKit's App Attest key id, per app and per device, stored with the Midgar ID when the ID is created or joined. App Store and TestFlight builds use App Attest's production environment whether or not the app has the App Attest entitlement (Apple, App Attest Environment entitlement), so released builds create it. |
| Contact Info, Name; Email Address; Physical Address | Yes | No | App Functionality | Versions before 1.4.0 only: the buyer and seller details inside an invoice, only in the Peppol document the person sends, which travels with the account key to the worker and on to the access-point provider. 1.4.0 sends no invoice off the device; the row goes once the worker's Peppol routes close. |
| Financial Info, Other Financial Info | Yes | No | App Functionality | Versions before 1.4.0 only: the amounts, VAT breakdown and bank details inside a sent Peppol document. Goes with the row above. |
| Photos or Videos | Yes | No | App Functionality | The photo picked for "draft line items from a photo", sent to mako and on to the AI provider after the person allows AI drafting. New with the bug board: also the pictures a person attaches to a report, up to four at a time, without their metadata, linked to the Midgar ID and deleted after 180 days at the latest. |
| User Content, Other User Content | Yes | No | App Functionality | The text of an AI description, what a drafted payment reminder is written from (the client's name and the invoice's number, amount and due date), and, for versions before 1.4.0, the Peppol transmission record the worker keeps (invoice number, recipient address, result). |
| Purchases, Purchase History | Yes | No | App Functionality, Analytics, Developer's Advertising | The App Store transactions of Pay Day Pro and credit packs. mako verifies each one from the signed App Store transaction and records it against the account and the Midgar ID, so Purchase History stays linked; the install attribution is joined to whether the person subscribed. |
| Usage Data, Advertising Data | Yes | No | Analytics, Developer's Advertising | Apple Ads attribution (campaign, ad group, keyword, country) that mako stores against the anonymous account. No advertising identifier. |
| Usage Data, Product Interaction | No | No | Analytics | The anonymous More Apps card events (opened, shown, tapped) that the portal sends to `api.midgarcorp.cc/v1/signals` through MidgarKit's anonymous signals client, with no Midgar ID, device identifier or `Authorization` header. Reading "Your Midgar" sends no event. (New with this release.) Through the same anonymous client the app also counts which of its features are used in a week, whether the install is free, on a trial, paying or lapsed, how soon after installing its main use was first reached and which version of a screen under test was shown, and, held back for six to forty-eight hours and counted one fact at a time, what led up to a purchase or to a renewal being turned off. Each is a word from a fixed list; none carries an identifier. |
| Diagnostics, Crash Data | No | No | App Functionality | When the app crashes or freezes, MidgarKit sends one crash card to `api.midgarcorp.cc/v1/signals/diagnostics`: the kind of fault, the code addresses on the stack, the app build, the OS version and the device model, at most five a day. It holds no memory, no message text, no file path, no Midgar ID and no device identifier, and the request carries no `Authorization` header. A TestFlight or development build sends none, and turning Usage Counts off in the app's settings stops it. |
| Diagnostics, Performance Data | No | No | App Functionality | Daily numbers from MetricKit, sent as anonymous counts through the same signals client: how long the app takes to start, how long it stopped responding, the memory it used and how often the system ended it. Usage Counts turns them off too. |
| User Content, Customer Support | Yes | No | App Functionality | New with the bug board (MidgarKit 4.28.0, decision D70): what a person writes in Report a Bug, the answers they get, and whether they pressed Me Too on a known problem, sent to `api.midgarcorp.cc/v1/board` with the Midgar ID and only when the person sends it. Kept until the person deletes it, or a year after the last thing that happened in it. A copy goes to a private GitHub repository under an id of its own, without the Midgar ID, and to Anthropic's Claude only after the person said yes to that on the board. Publish it before the first version that has the board goes on sale. |
| Diagnostics, Other Diagnostic Data | Yes | No | App Functionality | New with the bug board: the facts that go along with a report, shown to the person before they send it: the app's version and build, how it was installed, the system version, the device model, the language, the text size, the accessibility features in use, the kind of connection, Low Power Mode, what was bought in the app, how the person came to the page and, when they came from a crash's message, that crash's fingerprint. |

Everything else is "Data Not Collected".

## Data types answered "not collected", and why

- Contacts, Browsing History, Search History, Sensitive Info, Health & Fitness, Location: none.
- Other Diagnostic Data beyond what goes along with a report (row above): none. Only that, the crash cards and the daily performance numbers in the table leave the device; MetricKit's full reports never do. The log (`Library/Logs/payday.log`) stays on the device and is never uploaded.
- Other Data: none.

## Check before the label is entered

- Every call to mako and to the Pay Day worker now goes through `api.midgarcorp.cc`; the legacy `mako.midgarcorp.cc` and `payday-worker.guitaripod.workers.dev` addresses are no longer used by this build, so the data collected is unchanged apart from the Midgar ID and the portal counts.
- 1.4.0 (2026-12-18) stops sending invoices: the ZUGFeRD PDF and the XRechnung file are made and shared on the device. The label stays as it is while 1.3.x installs can still reach the worker's Peppol routes; when those routes close, drop the Name, Email Address, Physical Address and Other Financial Info rows from this file and `store/app-privacy.json`, and publish with `asc web privacy`.
- 1.5.0 opens e-invoices, emails saved as EML and signed P7M files the person received, and prints a logo, a signature or a seal on documents. All of it is read, checked and kept on the device, an email loads nothing from the internet, and no signature is looked up with its issuer, so it adds no row. One press leaves the device: "Check it with KSeF" or "SAT" opens the tax office's own page in the browser with an address that names the invoice, which is the person's own request to a third party and not collected by the app. The only traces are anonymous counts (the screen words `received` and `document`) and the format's name in the local log.
- Delete Account in the app erases the worker's Peppol transmission records first (`DELETE /v1/payday/v1/account`, `peppol_sends` keyed by the mako user id), then the mako account, then the local data. It does not erase the Midgar ID, which Midgar's other apps share; the policy gives the support address for that.
- Pay Day's purchases go through StoreKit 2 and MidgarStore: every purchase carries the Midgar ID as the App Store `appAccountToken`, and mako and the purchase ledger record it, so Purchase History stays linked to the account and the Midgar ID. RevenueCat is no longer in the app.

## Third-party SDK notes

- MidgarKit 4.3.1: `MidgarPortal` ships a manifest that declares Product Interaction for Analytics, not linked, matching the row above. `MidgarCore` (identity, HTTP, logging, signals) ships none and uses no required-reason API beyond the ones listed below. Anonymous signals send nothing else: MetricKit collection is not started.
- Cloudflare: hosts the gateway (`api.midgarcorp.cc`) and the services behind it, mako and the Pay Day worker, and may keep standard request logs (IP address) for a limited time; IP address is not a data type in the label.

## Required-reason APIs (in the manifest, not in the label)

- App: UserDefaults `CA92.1` (own settings), file timestamp `C617.1` (documents the person opens or exports).
