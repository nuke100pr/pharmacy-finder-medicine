# Module 1 · Stock database

## Reproduce the integration test

Use Bash, Docker, OpenSSL and a Linux x86-64 machine with adequate memory for SQL Server 2022 Developer Edition. The test runs entirely inside a local container. Review the [SQL Server container terms and prerequisites](https://learn.microsoft.com/en-us/sql/linux/quickstart-install-connect-docker) before running it. Developer Edition is for development and testing.

From the repository root, start a disposable instance with no network listener outside its container.

```bash
export MSSQL_SA_PASSWORD="Sc!9$(openssl rand -hex 16)"
docker run --name shelfcheck-test --network none --rm -d \
  -e ACCEPT_EULA=Y -e MSSQL_PID=Developer -e MSSQL_SA_PASSWORD \
  -e MSSQL_MEMORY_LIMIT_MB=2048 mcr.microsoft.com/mssql/server:2022-latest
unset MSSQL_SA_PASSWORD
docker logs shelfcheck-test
```

Wait for SQL Server to report that it is ready for client connections. The helper uses the sqlcmd binary bundled with the image. It reads the disposable administrator password inside the container. Do not use this helper or administrator login as an application connection.

```bash
database/sql -Q "SELECT @@VERSION"
database/tests/run.sh
```

The test creates a randomly named database, applies the ordered migrations, inserts fictional products and businesses, runs the checks and drops only the database it created. The receipt IDs and versions vary. SQL Server may report null-elimination warnings because the finder aggregates only qualifying evidence.

Expected final output includes both lines below. APPLIED and CONFLICT can appear in either order.

```text
PASS: visibility, isolation, expiry, negative stock, rollback and retry checks
PASS: two writers, one accepted, one stale. All batches reconcile.
```

Stop the disposable instance once finished.

```bash
docker stop shelfcheck-test
```

## Keep a local development database

Before stopping the container, use a fresh database name to inspect fixtures interactively. The container above is temporary. Use persistent storage and tested backups before keeping any important data.

```bash
database/sql -Q "CREATE DATABASE ShelfDev"
for file in database/migrations/*.sql; do
  database/sql -d ShelfDev < "$file" || break
done
database/sql -d ShelfDev < database/tests/inventory.sql
database/sql -d ShelfDev -Q "SELECT * FROM dbo.FindMedicine('Fixture','Sample City',NULL,1)"
```

The fixture changes the counts throughout its assertions. Its final receipt invalidates confirmation, so this query returns **Confirm with pharmacy**. The README example describes the earlier state immediately after physical verification.

## Contracts and limits

- [001](migrations/001_inventory.sql) creates tables, indexes and integrity checks. Apply it once. Migration 004 adds authentication, sessions and enterprise workflows.
- [002](migrations/002_apply.sql) defines ApplyMovement. It can run alone or inside the delivery transaction. A failed movement rolls back its enclosing transaction. Set tenant and actor from a verified membership in the API. The procedure checks active membership, but it cannot authenticate callers who have arbitrary SQL access. Do not expose it directly to browsers or devices.
- [003](migrations/003_finder.sql) returns public fields only. Supply the demo bit from trusted configuration and isolate production from fixtures. The caller must validate Windows timezone identifiers on registration. The query uses a 24-hour window and a local inclusive expiry date. A zero claim requires recent verification of every unexpired batch.
- The application principal should receive execute access to approved commands and read access only to scoped projections. Direct writes to batch, receipt and journal tables bypass the procedure. The test administrator intentionally has wider access to create fixtures and simulate time passing.
- The record of a successful operation includes the original version and movement. Later retries return that historical outcome. A fresh read is required for the current balance. SQL rowversion is an opaque binary token, never a timestamp.
- Corrections, receipts and withdrawals clear the old physical verification. A separate Verify command with zero delta sets the confirmation timestamp. The UI must make that distinction explicit.

| SQL error | API mapping |
| --- | --- |
| 51000 | Programming error, transaction ownership violation |
| 51001 | 400 incomplete command |
| 51002 | 403 denied membership |
| 51003 | 409 operation key reused |
| 51004 | 404 batch unavailable |
| 51005 | 409 stale version, ask staff to review |
| 51006 | 422 pack count outside range |
| 51007 | 422 expired usage |
| 547 | Check or reference constraint failed. Validate reason and sign at the API boundary. |

## What was exercised

SQL Server 2022 Developer Edition 16.0.4335.5 on Linux executed all migrations. Tests cover a foreign supplier reference, invalid membership, pending and demo isolation, city-area filtering, hidden price, fresh and stale evidence, expired stock exclusion, verified zero counts, duplicate commands, stale commands, negative quantities and rollback after an invalid movement sign. Two independent sqlcmd sessions then submit different UUIDs against the same five-pack batch version. Exactly one removal of four succeeds. Reconciliation checks balances, audit records and operation receipts.

This is a correctness test on a small fixture. It does not measure application throughput or verify an HTTP or mobile client.
