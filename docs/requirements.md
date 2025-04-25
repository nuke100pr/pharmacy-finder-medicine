# Software requirements and acceptance criteria

> Original design and acceptance targets. See the [implementation guide](../README.md) for current behaviour, verification and release limits.

## Scope

The first release serves one region per deployment. A tenant represents one independently managed pharmacy or clinic. A user may belong to several tenants and must choose an active membership. A product is a specific manufacturer, marketed name, ingredient, strength, dosage form and pack size. Inventory quantities count whole packs. Different strengths and pack sizes are separate catalogue entries.

The public service handles discovery and confirmation only. No prescriptions, symptoms, diagnoses, document uploads, patient identities, dosage advice, substitutes, payment or guaranteed availability. The initial verification flow records business fields and a review decision. Reviewers check evidence outside the product. A licence number alone never grants verification.

## Actors and permissions

| Actor | Permitted scope | Explicit boundary |
| --- | --- | --- |
| Visitor | Search and inspect approved public fields | No private inventory or requester data |
| Customer | Create an enquiry and read own status | Cannot reserve, change status or read another customer's request |
| Employee | View own tenant stock, receive, adjust, confirm counts and answer enquiries | Cannot change roles, verification or supplier terms |
| Owner | Employee actions plus staff, prices, suppliers, reports, thresholds and settings | Cannot verify own business |
| Clinic staff | Own requirements, internal usage and purchases, approved supplier offers | No pharmacy publishing or access to supplier private balances |
| Administrator | Review businesses, catalogue and reported issues, suspend access, inspect audit metadata | No automatic membership or stock mutation rights |
| Background worker | Deliver committed notifications and supplier messages | No interactive login or arbitrary tenant selection |

## Functional requirements

| ID | Requirement | Release test |
| --- | --- | --- |
| R01 | Register name, representative, business contact, address, city, area, regional time zone and licence reference. Verify, reject or suspend with a reason. | A new business stays invisible until reviewed. Suspension hides it immediately. Licence or ownership changes return it to review. |
| R02 | Manage memberships, invitations, revocation and sign-out. Protect the last active owner. | A revoked staff session fails on the next request. A guessed foreign batch ID returns 404. |
| R03 | Maintain manufacturer, active ingredient, brand, strength, form, pack, optional barcode and prescription class. | Duplicate barcodes fail. A scan of an unknown code offers manual search without silently creating a medicine. |
| R04 | Create a tenant listing, configure low and expiry thresholds, optional public price and visibility. Archive unused listings. | With price sharing disabled the customer receives no price or cost field. |
| R05 | Capture batch code, optional manufacture date, expiry, supplier, receipt date and optional cost. Record receipt, usage, damage, expiry disposal, correction and physical recount. | Every successful command creates exactly one movement. A negative result rolls back all writes. |
| R06 | Search by brand or ingredient with city and area filters. Show strength, form, pack, pharmacy contact, last confirmation and availability. | Expired stock, stale observations, unapproved pharmacies and demo stock never create a real positive result. |
| R07 | Route stock enquiries to the pharmacy and return a time-stamped confirmation, rejection or timeout. | A different pharmacy cannot see or answer the request. No response deducts stock. |
| R08 | Scan, search and queue operations offline in Flutter. Cache the last authorised tenant snapshot. | Restart offline, reconnect and deliver the same UUID twice. Only one movement posts. Display a version conflict for review. |
| R09 | Manage suppliers and multi-line purchases through Draft → Submitted → Confirmed → Received → Closed. Allow partial deliveries. | Two receipts can fulfil one line. Over-delivery fails. Closing requires full receipt. |
| R10 | Maintain clinic requirements by medicine and needed date, compare supplier offers, create draft purchases and track usage. | Fulfilment and usage stay within the clinic. An offer is separate from a verified pharmacy stock report. |
| R11 | Surface low, empty and near-expiry alerts, enquiries, purchase transitions and sync failures. | One open notification per condition. Refreshing the page never produces duplicates. |
| R12 | Report physical and eligible stock, inventory value, movement history, most adjusted items, expiry and purchasing history. | Reports reconcile to batch balances and movements. Missing costs are shown as unknown. |
| R13 | Exchange supplier catalogue and purchase XML. | Bad XML, unknown products and SOAP faults enter review. Retries preserve the external order reference. |
| R14 | Accept issue reports and support review, suspension, deletion requests and audit access. | A reviewer can resolve an issue without seeing unnecessary customer medical information. |

## Visibility policy

A listing must be enabled, owned by a verified participating pharmacy and in the requested data environment. An expiry date is valid through the end of that local calendar day under the initial configurable policy. Confirm local labelling rules before a pilot. Timestamp storage uses UTC. The service converts time using the pharmacy zone on the server.

A recent positive batch produces **Reported available**. Use the latest qualifying positive observation for the label. Stale or missing evidence produces **Confirm with pharmacy**. Only a recent complete zero count supports **Reported out of stock**. A delivery or adjustment does not silently refresh unrelated batches. A medicine search does not imply clinical suitability.

## Quality gates

- Customer pages work at 360 px, by keyboard, with screen-reader names and text status cues. Support loading, empty, stale, permission denied and disconnected states.
- Protect credentials with ASP.NET Core Identity, HTTPS, rate limits and session revocation. Keep search strings, tokens, licence details and contact records out of telemetry. Return safe errors with trace IDs.
- Reject invalid quantities, malformed dates and excessive payloads. Test simultaneous changes, lost responses, deadlocks, app restart and cross-tenant attempts against SQL Server.
- Define retention with the pilot operator before collecting data. Purge expired sessions and resolved enquiries on schedule. Pseudonymise closed accounts where accounting and audit obligations require record retention.
- Measure p50, p95, p99, failures and sample count separately for public search, adjustment and reconnect. Performance goals are set after representative measurements.
- Reservations remain disabled. A later release needs legal and licensed-pharmacist review, prescription controls, hold expiry and an independently tested allocation model.
