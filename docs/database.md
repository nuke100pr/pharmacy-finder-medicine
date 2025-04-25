# SQL Server database design

> Original design and acceptance targets. See the [implementation guide](../README.md) for current behaviour, verification and release limits.

## Ownership model

Use one database initially. Every private child references a parent through a key containing TenantId. Global identity and catalogue records are shared. A tenant is a pharmacy or clinic. Membership connects one user to one tenant and a role. A platform administrator is a separate authority and receives no implied membership.

EF Core must apply tenant filters for reads and stamp ownership on writes. Composite keys prevent foreign references but cannot prevent an unrestricted SELECT. Restrict runtime credentials, isolate public projections and test every access path, including raw SQL and workers. Consider separate databases when a contract demands physical isolation or a large tenant requires independent restore and capacity management.

```mermaid
erDiagram
  Users ||--o{ Memberships : joins
  Tenants ||--o{ Memberships : grants
  Roles ||--o{ Memberships : assigns
  Manufacturers ||--o{ Medicines : markets
  Medicines ||--o{ Inventory : listed
  Tenants ||--o{ Inventory : owns
  Inventory ||--o{ Batches : groups
  Suppliers o|--o{ Batches : supplies
  Batches ||--o{ Movements : changes
  Memberships ||--o{ Movements : records
  Movements ||--|| SyncReceipts : acknowledges
  Tenants ||--o{ AuditLogs : scopes
  Tenants ||--o{ Suppliers : manages
  Suppliers ||--o{ Purchases : receives
  Purchases ||--|{ PurchaseLines : requests
  PurchaseLines ||--o{ Deliveries : fulfils
  Deliveries o|--|| Movements : posts
  Inventory ||--o{ Enquiries : concerns
  Users ||--o{ Enquiries : requests
  Tenants ||--o{ Notifications : receives
```

## Relations and constraints

| Area | Tables and keys |
| --- | --- |
| Identity | Users with stable user ID and unique normalised login. Roles keyed by code. Memberships keyed by tenant and user with active flag. Identity credential and token tables belong to the API milestone. |
| Business | Tenants with kind, business contact, city, area, representative, restricted licence reference, demo flag, verification state and time zone. Review history records reviewer, reason and UTC time. |
| Catalogue | Manufacturers with unique name. Medicines with compound product identity and filtered unique barcode. Keep leading zeroes. Unknown prescription class defaults to review. |
| Inventory | One listing per tenant and product. Public visibility defaults off. Use exact decimal prices and costs, integer pack counts and separate low-stock and expiry thresholds. |
| Batches | Unique tenant, product and batch code. Include expiry, optional manufacture and supplier, receipt time, quantity, count confirmation time and SQL rowversion. |
| Movements | Append-only signed pack deltas and resulting counts with actor and UTC time. Zero delta allowed only for physical verification. Corrections require a new movement. |
| SyncReceipts | Unique tenant and operation UUID with immutable original input, movement ID, quantity and version after commit. Retain while offline commands can be replayed. |
| AuditLogs | Tenant, actor, action, target and UTC time. Do not copy passwords, customer searches or raw licence data. |
| Procurement | Suppliers, supplier offers, purchases, lines and deliveries. Link each delivery to one movement. Require matching product and tenant, positive line units, bounded cumulative receipts and stable partner reference. |
| Customer | Enquiries keyed by ID with requester, tenant, product, state, creation, response and timeout. Reservation tables deferred until policy approval. |
| Operations | Notifications with a unique open condition key, outbox with retry count and lease time, reports with assigned reviewer and resolution time. Clinic requirements include needed date and quantity. |

## Write protocol

1. Validate user, tenant, active membership and stock permission. The API derives the actor from authenticated state.
2. Open a transaction. Lock the operation key or its missing-key range. If recorded, compare actor, batch, expected version, reason and delta. Return the original result only for an exact retry.
3. Lock the scoped batch. Compare the expected version and validate signed arithmetic in a wider type. Reject invalid signs, overflow and negative outcomes.
4. Write the balance, movement, receipt and audit. A recount updates the confirmation timestamp even at zero delta. Other operations invalidate the old confirmation until a physical count is recorded.
5. Commit before returning. A failure rolls back every effect. Retry a deadlock victim with the original UUID. Escalate a stale version to review.

## Reading and reconciliation

Index membership and batch keys for exact lookups, tenant/product/expiry for availability and tenant/batch/movement for history. Use bounded ranges and stable cursor ordering. Compare each batch count with the sum of deltas from its zero opening balance. Physical value uses remaining packs times known unit cost. Report the number of batches without costs. Show expired stock separately. Record SQL execution plans before adding text-search indexes or materialised totals.

Schema migrations run in numeric order with separate deployment credentials. Keep changes backward compatible during rollout. Restore a backup in isolation and rerun reconciliation before cutover. Never use an in-memory EF provider to validate SQL Server rowversion semantics.
