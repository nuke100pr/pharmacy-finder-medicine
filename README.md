# ShelfCheck · Pharmacy Inventory & Medicine Finder

Find a participating pharmacy that recently reported a medicine in stock. Ask the pharmacy to confirm before travelling. Behind that search, pharmacy teams track batches, expiry dates, deliveries and corrections across web and mobile devices.

**Project status** — Design and first SQL Server module complete. The ASP.NET Core API, Angular clients, Flutter app, SOAP adapter and public deployment are planned. No live pharmacy listings, patient records, medicine sales or reservation service. Examples use fictional products and businesses. The platform will offer stock information only, without medical advice or automatic substitutions.

[Requirements](docs/requirements.md) · [Architecture](docs/architecture.md) · [Technology choices](docs/stack.md) · [Database](docs/database.md) · [Repository layout](docs/layout.md) · [Roadmap](docs/roadmap.md)

## Run the first module

Follow the [SQL Server quickstart](database/README.md) to start an isolated developer instance. Run `database/tests/run.sh` to apply the migrations to a fresh database and exercise the stock workflow. The test uses fictional records only.

| Implemented component | What to inspect |
| --- | --- |
| [Shared SQL Server schema](database/migrations/001_inventory.sql) | Tenant keys, catalogue identity, supplier references, batches and audit records |
| [Stock movement procedure](database/migrations/002_apply.sql) | Authorisation checks, UUID retries, transaction rollback and rowversion conflicts |
| [Medicine finder query](database/migrations/003_finder.sql) | Public field selection, price visibility, expiry and confirmation age |
| [Integration tests](database/tests/) | Fictional fixtures, competing writers and reconciliation |

**Verified on SQL Server 2022 Developer Edition.** Two sessions tried to remove four packs from the same five-pack snapshot. One succeeded, one received a conflict and the remaining balance reconciled to one. This is a database result. The web and device journeys below describe the planned product.

## Why stock counts can mislead

Consider a fictional product at a verified shop. A customer searches at 10:00 local time. The proposed freshness window is 24 hours.

| Batch | Physical packs | Last checked | Expiry | Public interpretation |
| --- | ---: | --- | --- | --- |
| A | 8 | 09:50 today | Yesterday | Excluded |
| B | 5 | Two days ago | Next year | Needs confirmation |
| C | 3 | 09:30 today | Next month | Recently reported |

The owner sees 16 physical packs and 8 unexpired packs. The customer sees **Reported available · checked at 09:30**, the matching strength and pack, and a contact option. The site never publishes exact counts, cost or batch codes. If C runs out, the label changes to **Confirm with pharmacy**. The five older packs cannot support a current availability claim.

## How the parts fit together

```mermaid
flowchart LR
  Customer[Customer] --> Finder[Angular public finder]
  Owner[Owner or clinic] --> Desk[Angular dashboard]
  Staff[Employee] --> Mobile[Flutter scanner and queue]
  Finder --> API[ASP.NET Core REST API]
  Desk --> API
  Mobile --> API
  API --> DB[(Microsoft SQL Server)]
  API --> Outbox[Background delivery]
  Outbox --> Adapter[SOAP adapter]
  Adapter --> Supplier[Supplier system]
```

### Decisions worth discussing in an interview

| Question | Decision and trade-off |
| --- | --- |
| Why one backend? | A modular monolith keeps adjustment, movement, audit and retry receipt inside a single database transaction. Supplier downtime stays outside that transaction. |
| Why a shared database? | One catalogue and migration path simplify onboarding. Every private relation carries a tenant key. Composite foreign keys, scoped reads and isolation tests are essential. |
| How does offline work avoid lost updates? | Save a signed quantity change with a UUID and observed row version. Acknowledge committed retries before checking version. Stale commands require a human decision. |
| Why track batches? | Two packs of the same medicine may expire on different days. Expiry and freshness must be evaluated before aggregation. |
| How does the public view protect business information? | A field allowlist exposes verified contacts, product details, optional permitted price and a freshness label. Private ORM entities stay behind the API. |
| Why SOAP as a separate adapter? | The adapter translates XML contracts and faults at the boundary. Angular and Flutter can keep a consistent JSON contract. |

## Release sequence

1. **Web MVP** — Register a pharmacy, verify it, receive stock, search by ingredient and request confirmation.
2. **Mobile** — Scan a barcode, adjust stock offline and reconcile conflicting changes.
3. **Enterprise workflows** — Add procurement, clinic requirements, alerts, reporting and supplier exchange.
4. **Pilot** — Validate privacy, accessibility, retention, backups and operational readiness before onboarding genuine pharmacies.

The [roadmap](docs/roadmap.md) defines working acceptance scenarios. The [skills map](docs/stack.md) separates planned work from evidence. SAP is conditional on a legitimate sandbox. No SAP connection or performance result is claimed.
