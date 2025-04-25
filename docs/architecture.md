# Architecture and request flow

> Original design and acceptance targets. See the [implementation guide](../README.md) for current behaviour, verification and release limits.

## Deployment boundary

Serve the public finder and authenticated Angular routes on one HTTPS origin with ASP.NET Core. Flutter uses the same versioned REST API. One deployment contains feature modules, a hosted worker and an EF Core SQL Server context per request or background job. Modules exchange typed application commands. The SOAP adapter is the only component that understands supplier-specific envelopes.

```mermaid
flowchart TB
  Browser[Angular finder and dashboard] --> Gate[HTTPS · limits · validation]
  Phone[Flutter scanner and local SQL queue] --> Gate
  Gate --> Session[Identity and membership policy]
  Session --> Catalogue[Catalogue and verification]
  Session --> Stock[Inventory and sync]
  Session --> Buying[Procurement and clinics]
  Session --> Questions[Enquiries and feedback]
  Gate --> Read[Public search projection]
  Read --> Store[(SQL Server)]
  Catalogue --> Store
  Stock --> Store
  Buying --> Store
  Questions --> Store
  Store --> Jobs[Outbox and expiry worker]
  Jobs --> Inbox[Dashboard notifications]
  Jobs --> SOAP[SOAP client]
  SOAP --> Partner[Approved supplier endpoint]
```

## Module responsibilities

| Module | Inputs and decisions | Outputs |
| --- | --- | --- |
| Identity | Resolve user and active membership on the server, recheck suspension and role | Immutable request context or denial |
| Registration | Validate business fields and administrator review | Verification state and audit |
| Catalogue | Canonicalise units and names, check barcode and compound identity | Product ID or manual review |
| Inventory | Validate batch ownership, delta, reason, version and operation ID | Receipt, movement, balance and audit |
| Finder | Match names and location, evaluate expiry and freshness before aggregation | Allowlisted product and pharmacy cards |
| Enquiries | Validate requester ownership or pharmacy membership and state | Time-stamped status and notification |
| Procurement | Validate supplier, line, state and cumulative receipts | Orders, delivery movements and outbox |
| Reporting | Aggregate scoped rows for a bounded period | Quantities, values, trends and missing-cost counts |
| Integration | Validate partner configuration and XML contract | Mapped offers, supplier reference or review item |

## Online and offline adjustment

```mermaid
sequenceDiagram
  actor E as Employee
  participant F as Flutter
  participant Q as Local queue
  participant A as ASP.NET Core
  participant S as SQL Server
  E->>F: Scan and select batch
  F->>Q: Persist UUID, delta and observed version
  Q->>A: Send next pending command
  A->>A: Resolve membership and validate payload
  A->>S: Apply stock movement in transaction
  alt Same operation and payload
    S-->>A: Original receipt
  else Stale version or insufficient packs
    S-->>A: No mutation
    A-->>Q: 409 and authorised current snapshot
    Q-->>E: Review count and choose discard or new command
  else Valid command
    S->>S: Write balance, movement, audit and receipt
    S-->>A: Committed quantity and version
  end
  A-->>Q: Receipt for successful or repeated command
```

Use a UUID generated once at capture. Persist it before showing success. Local states are Pending, Sending, Applied, Review and Discarded. Reset interrupted Sending operations to Pending on startup. One queue per user and tenant prevents a subsequent login from inheriting unsent writes. Keep a provisional quantity separate from the server snapshot. Serialise changes per batch. Only advance an offline successor to its immediate predecessor's returned version when the predecessor was acknowledged. A conflict blocks that batch while unrelated work continues.

Use bounded exponential backoff with jitter on transport failure, 429 and transient server errors. Honour Retry-After. Pause on 401 for reauthentication and quarantine denied work on 403. A 409 requires a new observation and explicit user action. Retry the same command if the commit outcome is unknown. Never edit an operation that may already have committed.

## Discovery and confirmation

```mermaid
sequenceDiagram
  actor C as Customer
  participant API as Finder API
  participant DB as SQL Server
  actor P as Pharmacy
  C->>API: Ingredient, city and area
  API->>DB: Verified published listings and eligible evidence
  DB-->>API: Public projection only
  API-->>C: Product, pharmacy contact, label and time
  C->>API: Authenticated stock enquiry
  API->>DB: Insert pending enquiry and notification
  P->>API: Confirm or decline
  API->>DB: Check tenant, role and pending state
  C->>API: Read own enquiry
  API-->>C: Status and response time
```

An enquiry is informational. Confirmation does not decrement inventory or guarantee a pack. Never show customer details to a different pharmacy. Recheck verification on every public read. Avoid caches containing private data. A future public cache must expire on both the freshness boundary and local midnight and be invalidated on suspension.

## Procurement and supplier exchange

Draft lines can change. Submission freezes the requested units and writes an outbox message in the same transaction. A worker claims a short lease and sends a SOAP request outside database locks. The supplier confirms with a stable external reference. Retry only when the partner guarantees idempotency. For an ambiguous response without that guarantee, reconcile manually before resending. Accept partial deliveries against confirmed lines, attach each to a batch and move to Received only after every line balances. Closing prevents further deliveries.

Use an HTTPS endpoint selected from an operator allowlist, a secret store, request deadlines, bounded XML size, prohibited DTDs, disabled external entities and schema validation. Match incoming products by vetted identifiers. Stage ambiguous catalogue items for manual mapping. Record fault category and correlation ID without raw XML. Use a mock supplier in development. A real SAP adapter requires a sandbox, agreed message contract and credentials.

## Proposed REST contract

Base path /api/v1. Use secure HttpOnly SameSite browser cookies with antiforgery tokens on writes. Flutter uses short-lived bearer credentials and rotated refresh tokens in platform secure storage. Derive tenant context from a validated active membership. Reject unexpected tenant fields. List endpoints use a bounded cursor and return items and nextCursor.

| Endpoint | Access | Request → result |
| --- | --- | --- |
| POST /auth/register, /auth/login, /auth/logout | Customer or staff | Credentials or session → principal or revocation |
| GET /auth/me | Signed in | Roles and active organisation |
| POST /pharmacies | Prospective owner | Business and representative details → pending review |
| GET /pharmacies, /pharmacies/{id} | Public | Approved contact cards |
| PATCH /pharmacies/{id} | Owner | Own settings → updated state |
| PATCH /admin/pharmacies/{id}/review | Administrator | Decision and reason → audit ID |
| GET /medicines/search, /medicines/{id} | Public | q, city, area → visible matches |
| POST /medicines | Catalogue administrator | Product identity → unique ID |
| GET /inventory, /inventory/batches, /inventory/low-stock, /inventory/expiring | Stock staff | Own rows with version tokens |
| POST /inventory/adjustments, /sync/stock-movements | Stock staff | One immutable command → committed receipt |
| GET /sync/status | Own staff account | Operation ID → original receipt |
| POST /stock-enquiries, GET /stock-enquiries/{id} | Customer | Listing ID → own pending or answered enquiry |
| PATCH /stock-enquiries/{id}/status | Recipient staff | Decision and expected version → status |
| GET or POST /suppliers | Owner or clinic buyer | Contact details → scoped supplier |
| GET or POST /purchase-requests | Buyer | Supplier and medicine lines → draft |
| PATCH /purchase-requests/{id}/status | Buyer | Transition and version → order snapshot |
| POST /purchase-requests/{id}/receipts | Receiving staff | Line, batch, packs and UUID → movement |

Example adjustment body with an opaque eight-byte version encoded in base64

```json
{"operationId":"5e285e21-6b99-4633-96c6-802ef12c610a","batchId":42,"delta":-2,"reason":"Damage","expectedVersion":"AAAAAAAAAAE="}
```

Success includes operationId, movementId, quantityAfter and version. Return application/problem+json with status, stable code and traceId. Use 400 for malformed requests, 401 for invalid sessions, 403 for insufficient authority, 404 for inaccessible scoped objects, 409 for state conflicts or UUID misuse, 422 for impossible business inputs, 429 for throttling and 503 for transient dependency failure. Never include database exception details.
