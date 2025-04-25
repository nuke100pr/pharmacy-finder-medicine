# Running and operating ShelfCheck

## Existing SQL Server

The local demo launcher creates its own SQL Server Developer container. For a separate installation use SQL Server 2022 with an empty database, a deployment login and a supported client such as sqlcmd. Apply the files in database/migrations in lexical order with error stopping enabled. Preserve GO batch separators. Only run database/demo.sql on a new fictional database. Existing users of the first database milestone should reapply 002_apply.sql for nested procurement transactions and then apply 004_platform.sql. Never replay 001 against an existing schema.

Set ConnectionStrings__Shelf to a SQL Server connection string through the environment or a secret manager. Require TLS and validate certificates outside local development. Use a dedicated runtime login with access to the required tables, sequence, function and adjustment procedure. Restrict direct SQL network access to the application and deployment operators. The service uses explicit tenant predicates and parameterised commands. An unrestricted SQL login can bypass application safeguards. Harden grants and audit the service identity before a real pilot.

```bash
(cd web && npm ci && npm run build)
dotnet build backend
ASPNETCORE_ENVIRONMENT=Development Demo=true dotnet run --project backend --no-launch-profile --urls http://127.0.0.1:5180
```

Build Angular first. The build runs the Angular compiler, the Angular linker and esbuild into backend/wwwroot. The server serves that directory and falls back to index.html for client-side routes.

## Configuration

| Variable | Meaning |
| --- | --- |
| ConnectionStrings__Shelf | Required SQL Server connection string |
| BootstrapPassword | Creates Administrator if no admin exists. Use a random secret of at least ten characters. Remove after provisioning. |
| Demo | Defaults true. The server sets registration and public lookup mode. Keep demonstration and real deployments in separate databases. |
| SoapUrl | Optional operator-selected SOAP 1.1 endpoint. Only development accepts loopback HTTP. |
| SoapTenant and SoapSupplier | Numeric identifiers that bind the optional connection to exactly one tenant and supplier |
| ASPNETCORE_ENVIRONMENT | Development only on a trusted local computer. Production requires HTTPS at the edge for secure cookies. |

## Deployment template

Use a provisioned SQL Server and a Linux host with a domain, Docker and Caddy. Build from the repository root. Provide a protected environment file outside the checkout and remove the bootstrap secret after creating the first administrator.

```bash
docker build -t shelfcheck:local .
docker run -d --name shelfcheck --restart unless-stopped \
  --env-file /secure/shelfcheck.env -p 127.0.0.1:8080:8080 shelfcheck:local
```

The container binds HTTP internally. Set DOMAIN in the Caddy service environment and load deploy/Caddyfile. Route only HTTPS traffic to the application. Use a database DNS name reachable inside the container. Configure trusted proxy addresses and rate limiting at the edge so clients behind a proxy do not share a single quota. Disable query-string logging and network body capture. Never send real customer searches or licence details to analytics. The demo script uses an elevated SQL login on loopback and is unsuitable for production.

## SOAP development test

Run the demo and load the sample catalogue. In another terminal run `python3 tests/supplier.py`. Run the API journey with SOAP_TEST=1 and the same BootstrapPassword used to initialise the administrator. It prints tenant and supplier IDs. While the test is paused, restart the API on the same database with SoapUrl=http://127.0.0.1:5199/ and SoapTenant and SoapSupplier matching those IDs. Press Enter in the test terminal.

The partner contract uses urn:shelfcheck:supplier:v1 with Catalogue and Order operations. An offer contains barcode, packs and price. An order carries a reference and barcode lines. Catalogue imports replace a supplier snapshot atomically. An unrecognised barcode rolls back the import. Submitted purchases create outbox records only for the configured partner. A worker checks at 15-second intervals. Sent indicates transport acknowledgement. The buyer still confirms the business order. A fault or ambiguous delivery results in Review. Reconcile with the partner before manual redelivery. Never assume a failed HTTP response means that the supplier did not receive the order. Real partner authentication, contract mapping and operational review remain deployment-specific.

## Recovery and release

Monitor database space, failed logins, expiry of verified counts, reconciliation errors, queue age and Review outbox records. The hosted worker expires pending enquiries after 24 hours, removes answered or expired enquiries after 30 days, deletes resolved issues after 90 days from creation and prunes expired sessions. These are pilot defaults requiring local policy review. No medical documents are accepted.

Back up SQL Server before migrations. Restore to an isolated instance, compare each batch with the sum of its movements, validate receipts and audit rows, and clear sessions before routing traffic to the restore. Never run the fixture-specific test suite against operational data. Use the previous container image only with a compatible schema. Complete the [pilot checklist](roadmap.md) before onboarding real businesses. The deployment template has not been exercised on a public host.
