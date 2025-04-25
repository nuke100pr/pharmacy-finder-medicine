# ShelfCheck · Pharmacy Inventory & Medicine Finder

Search by medicine or active ingredient, see when a pharmacy last checked a batch and ask staff to confirm availability before travelling. Pharmacy teams can receive deliveries, record damage, reconcile physical counts and work through connectivity outages.

**Runnable development release** · ASP.NET Core 10 · EF Core · SQL Server 2022 · Angular 20 · Flutter · SOAP 1.1

[Run locally](#run-locally) · [Try a workflow](#try-a-workflow) · [Design decisions](#design-decisions) · [API](#api) · [Tests and measurements](#tests-and-measurements) · [Deployment](docs/operations.md)

![ShelfCheck demo showing the medicine search and pharmacy availability cards](docs/finder.png)

**Demonstration mode is on by default.** Sample businesses, prices, counts and products are fictional. ShelfCheck does not dispense medicines, process payments, recommend substitutions, take prescriptions or guarantee stock. A confirmation request never reserves inventory. Real pharmacy onboarding and public hosting have not taken place.

## Run locally

Use Linux x86-64, Docker, Bash, OpenSSL, Node.js 24 with npm and the .NET 10 SDK. Allow space for the SQL Server image and database. Review [Microsoft's SQL Server Developer terms and prerequisites](https://learn.microsoft.com/en-us/sql/linux/quickstart-install-connect-docker) before accepting the licence for local development.

```bash
git clone https://github.com/nuke100pr/pharmacy-finder-medicine.git
cd pharmacy-finder-medicine
ACCEPT_EULA=Y ./deploy/demo.sh
```

The launcher starts a loopback-only development database on port 14333, applies the schema and fictional seed on first use, builds Angular and runs the API. Choose a private **Administrator** password of 10–128 characters at the first prompt. Subsequent launches reuse the same container and database. A later password prompt does not reset an existing administrator.

1. Open [localhost:5180](http://127.0.0.1:5180) and select **Try the sample search**. It looks up Sample Relief in Pune.
2. Use **Sign in → Create a new account** for a customer or owner. Use **Administrator** separately for review and catalogue management.
3. Stop the API with Ctrl+C. Use `docker stop shelfcheck-local` to stop the database. Removing this container also removes its local data.

The sample verification timestamps age naturally. After 24 hours, the finder asks for fresh confirmation. See [operations](docs/operations.md) for existing databases, environment variables, HTTPS, deployment and SOAP setup. See the [mobile guide](mobile/README.md) to run the Flutter client against a trusted HTTPS origin.

## Try a workflow

### From a new shop to a searchable listing

1. Create an account. Under Account, register a fictional pharmacy with a business name, contact, location, representative and licence reference.
2. In a separate browser profile sign in as Administrator. Open Admin, inspect the business and record a review decision with a reason. In a genuine deployment verification must include external checks.
3. In the owner workspace choose Stock. Select a catalogue product, configure thresholds, enable Published and optionally enable price display. Save the listing.
4. Create an empty batch with an expiry date. Select Adjust and post a **Receipt** of 12. After a physical count, choose **Verify** with delta 0. The public finder now has current evidence.
5. Search from a customer account, request confirmation and check Account for the status. Staff can confirm a current positive observation or decline under Enquiries.

### Team, mobile and procurement

- **Team** assigns existing logins to the business. Revocation invalidates sessions for that membership. Switch between authorised businesses under Account.
- **Stock** accepts positive receipts, negative usage, damage and disposal, signed corrections and zero-delta verification. Stock history records the actor, time, signed change and resulting count.
- **Purchases** manages suppliers, clinic needs, offers and orders. Create a draft, submit it, confirm acceptance, then receive stock against a batch from the same supplier. Select the purchase when recording the receipt. Multiple partial deliveries can fulfil a line. Only a fully received order can close.
- **Overview** shows eligible packs, known inventory cost, missing cost data, low and expired stock, usage, frequent adjustments and history. An activity poll prompts staff to refresh when tracked changes arrive.
- **Flutter** scans a barcode or accepts manual search. It caches counts, stores each pending delta securely and shows rejected changes for human review. New batches require connectivity. Android schedules background work. iOS syncs while open and on resume.

## Design decisions

```mermaid
flowchart LR
  Customer --> Finder[Angular finder]
  Staff --> Desk[Angular dashboard]
  Staff --> Device[Flutter scanner]
  Device --> Queue[Secure local queue]
  Finder --> Host[ASP.NET Core REST API]
  Desk --> Host
  Queue --> Host
  Host --> Access[Identity and tenant checks]
  Access --> Stock[Inventory and enquiries]
  Access --> Buying[Clinic and procurement]
  Stock --> DB[(SQL Server)]
  Buying --> DB
  DB --> Worker[Outbox worker]
  Worker --> SOAP[SOAP adapter]
  SOAP --> Supplier[Configured supplier]
```

| Decision | Rationale and trade-off |
| --- | --- |
| Modular monolith | One process hosts the API and background jobs. A single transaction can cover stock, receipts, audit and procurement. Slow partner requests stay outside the database transaction. |
| Shared database | Global products can be reused across pharmacies. Every private query must scope by tenant. Composite foreign keys prevent attaching a foreign supplier or batch. SQL privileges and cross-tenant tests remain important. |
| C# and EF Core | EF manages user entities, connections and transactions. Parameterised SQL handles reporting and the stock procedure. Versioned SQL scripts are the schema authority. |
| Angular | The public finder and staff routes share forms, API handling and accessible tables. Standalone components, signals, reactive forms and ahead-of-time compilation keep the UI in one workspace. |
| Authentication | ASP.NET Core Identity password hashing, random opaque 12-hour sessions and server-side token digests support revocation. Browsers use HttpOnly SameSite Strict cookies with Secure in production. Mobile uses bearer tokens. Writes require a custom header and the app grants no cross-origin access. |
| Access control | The server resolves active membership from the session. Staff can adjust stock. Owners administer the team. Owners and clinic buyers handle procurement. Administrator review does not implicitly confer tenant membership. |
| Exact inventory | Whole packs and decimal INR fields avoid floating-point stock and cost errors. The catalogue distinguishes ingredient, strength, dosage form, manufacturer and pack size. Unknown classifications default to review. |
| Offline conflicts | A UUID identifies one command. A SQL rowversion identifies the observation it was based on. An exact duplicate returns the original receipt. Stale commands cannot overwrite a newer count. One pending change per batch intentionally limits ambiguous offline edits. |
| Freshness | The server evaluates the local expiry day and 24-hour confirmation window before aggregation. Quantity changes invalidate that batch's old count. The public response excludes quantities, costs, staff identities and licence data. |
| Integration | A SOAP adapter maps supplier XML at the boundary. The worker claims submitted orders from a SQL outbox. Uncertain deliveries enter Review to prevent unintentional second orders. |
| Operations | The worker expires enquiries after 24 hours and prunes old resolved data. The initial client uses refreshable views and activity polling. Larger deployments need pagination, workload testing and more granular access policies. |

### Why a physical count can mislead

| Batch | Physical packs | Last checked | Expiry | Public evidence |
| --- | ---: | --- | --- | --- |
| A | 8 | Today | Yesterday | Excluded |
| B | 5 | Two days ago | Next year | Stale |
| C | 3 | Today | Next month | Recently confirmed positive |

The owner sees 16 physical packs and 8 unexpired packs. The customer sees **Reported available** with C's timestamp. If C runs out, the label becomes **Confirm with pharmacy**. A recent count of zero for every eligible batch supports **Reported out of stock**.

### What happens when two employees change the same batch?

```mermaid
sequenceDiagram
  participant F as Flutter or web
  participant A as ASP.NET Core
  participant S as SQL Server
  F->>A: UUID, batch, signed delta, observed version
  A->>S: Resolve authenticated tenant and actor
  A->>S: ApplyMovement
  S->>S: Lock operation key and validate membership
  alt Accepted UUID with matching payload
    S-->>A: Return original receipt
  else Stale observation or insufficient stock
    S-->>A: Roll back and return conflict or validation error
  else Valid change
    S->>S: Update batch, movement, audit and receipt
    S-->>A: Return resulting count and version
  end
  A-->>F: Acknowledge or request review
```

A linked delivery also checks the supplier, requested medicine and outstanding packs. Its outer transaction includes the purchase line and delivery record. The tests submit two removals of four against the same five-pack snapshot. One succeeds and the other conflicts. Reconciliation finds one pack remaining.

## Repository guide

| Path | Responsibility |
| --- | --- |
| [backend](backend/) | C# host, authentication, EF Core, inventory, procurement, SOAP and background jobs |
| [web/src](web/src/) | Angular finder, staff desk, account, platform administration and shared components |
| [mobile/lib](mobile/lib/) | Dart UI, scanner, secure cache, queue and Android worker |
| [database/migrations](database/migrations/) | Schema, constraints, stock transaction, public projection and platform tables |
| [database/tests](database/tests/) | Disposable SQL Server fixtures, concurrent writers and reconciliation |
| [tests](tests/) | HTTP integration journey, browser tests and loopback SOAP supplier |
| [deploy](deploy/) | Local launcher and HTTPS reverse-proxy configuration |

## API

The base path is `/api/v1`. Inspect the [OpenAPI snapshot](docs/openapi.json) or [running contract](http://127.0.0.1:5180/openapi/v1.json). All writes require `X-Shelf: 1`. Use the browser session cookie or send `X-Client: mobile` at login and pass the returned token as a bearer credential. The server resolves roles on each protected call.

| Resource | Routes and purpose |
| --- | --- |
| Identity | POST /auth/register, /auth/login, /auth/logout, /auth/switch/{id} and GET /auth/me |
| Discovery | GET /medicines/search?q=Sample&city=Pune, /medicines/{id}, /pharmacies and /pharmacies/{id} |
| Staff | POST /pharmacies, GET or POST /employees, PATCH /employees/{id} and /pharmacies/{id} |
| Inventory | GET or POST /inventory and /inventory/batches, POST /inventory/adjustments |
| Reporting | GET /inventory/low-stock, /inventory/expiring, /inventory/history, /inventory/analytics and /activity |
| Sync | POST /sync/stock-movements and GET /sync/status?operationId=… |
| Enquiries | POST or GET /stock-enquiries, GET /inbox and PATCH /stock-enquiries/{id}/status |
| Buying | GET or POST /suppliers, /requirements and /purchase-requests, PATCH /purchase-requests/{id}/status |
| Supplier exchange | POST /suppliers/{id}/catalogue and GET /offers |
| Review | GET /admin, PATCH /admin/pharmacies/{id}/review, POST /medicines and POST /issues |

Example stock change. Replace the batch ID and version with the values from the current batch response. For a linked receipt include purchaseId.

```json
{"operationId":"5e285e21-6b99-4633-96c6-802ef12c610a","batchId":42,"delta":-2,"reason":"Damage","expectedVersion":"AAAAAAAAAAE="}
```

Success returns operationId, movementId, quantityAfter and version. Reuse the same UUID and body after an uncertain network outcome. Review 409 conflicts before issuing a new operation. Other responses include 400 malformed input, 401 expired session, 403 denied action, 404 unavailable record, 422 invalid stock change, 429 rate limit, 502 supplier failure and 503 transient database failure.

## Tests and measurements

Use a disposable demonstration database. The API and browser tests create users and fixtures. Set BootstrapPassword in the test shell to the administrator password used at setup. Set CHROMIUM if the executable is outside /usr/bin/chromium.

```bash
SQL_CONTAINER=shelfcheck-local database/tests/run.sh
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r tests/requirements.txt
read -rs -p 'Demo administrator password: ' BootstrapPassword
export BootstrapPassword
MEASURE=1 python3 tests/journey.py
python3 tests/browser.py
python3 tests/dashboard.py
(cd mobile && flutter pub get && flutter analyze && flutter test)
```

| Check | Observed result |
| --- | --- |
| .NET 10 build and Angular production compilation | Passed |
| SQL Server 2022 | Rollback, foreign supplier denial, fresh and expired batches, duplicate protection, two writers and reconciliation passed |
| API journey | Review, authentication, tenant isolation, retries, negative stock, customer enquiry, partial receipt, over-delivery denial and revocation passed |
| Chromium | Search, account creation, enquiry and sign-out passed at 1440 and 390 px. Owner onboarding through listing, batch adjustment and reporting passed. |
| Flutter | Static analysis clean. Three tests passed, including mocked secure storage, interrupted upload, identity isolation and conflict review. |
| SOAP | Catalogue import and purchase exchange passed with the [local supplier](tests/supplier.py). No live partner or SAP system was used. |

One development run used a warm local .NET server and SQL Server 2022 on Linux. The Python client issued five warm-ups and 40 sequential HTTP requests per operation. The table shows the median and the 38th sorted sample for p95.

| Operation | Median | p95 |
| --- | ---: | ---: |
| Public search | 7.41 ms | 52.31 ms |
| Physical verification through sync | 11.12 ms | 43.66 ms |
| Retry of an accepted UUID | 5.87 ms | 21.57 ms |

These small-fixture timings include loopback HTTP and SQL work. They exclude mobile connectivity delays, the public internet and concurrent production traffic.

## Interview guide

- **Why use both a UUID and rowversion?** The UUID resolves a lost reply. The version detects another employee's intervening change. Either mechanism alone leaves one problem unsolved.
- **How do you debug an incorrect count?** In Visual Studio, break in Inventory.Apply for the operation ID. Compare the authenticated tenant, expected version and delta. Inspect the movement and receipt before attempting a correction.
- **How would you scale search?** Measure actual execution plans first. The current substring comparison can scan the catalogue. Introduce indexed prefix or full-text matching as the data grows, preserving immediate suspension and expiry rules.
- **Why keep SOAP separate?** An external supplier can require XML, specific namespaces and acknowledgement semantics. Only the adapter needs to understand those details. Clients keep their JSON contract.

**Resume summary** — Built a multi-tenant pharmacy inventory and medicine finder with ASP.NET Core, EF Core, SQL Server, Angular and Flutter. Implemented batch-level expiry and stock verification, idempotent offline movements, partial procurement receipts and a SOAP adapter tested against a local supplier.

## Release boundary

The repository includes source, migrations, tests and deployment templates. The application was run locally. Public hosting, native device camera and scheduling checks, signed mobile builds, partner credentials, real licence verification and a live pilot remain outside the verified release. The Docker deployment and one-command launcher are provided for reproducibility. The components were tested individually in the development environment.

Read the [operations guide](docs/operations.md), [mobile instructions](mobile/README.md) and [pilot checklist](docs/roadmap.md) before release. The original [requirements](docs/requirements.md), [architecture](docs/architecture.md), [database ER diagram](docs/database.md), [skills matrix](docs/stack.md) and [layout proposal](docs/layout.md) preserve the design history. The implementation and limitations above describe the current repository.
