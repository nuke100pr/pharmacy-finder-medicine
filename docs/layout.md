# Repository layout

> Original design and acceptance targets. See the [implementation guide](../README.md) for current behaviour, verification and release limits.

One repository keeps changes to the mobile command, HTTP model and SQL constraints reviewable together. This is a target map. Add buildable modules as each milestone lands.

```text
pharmacy-finder-medicine/
├── README.md
├── docs/
│   ├── requirements.md
│   ├── architecture.md
│   ├── stack.md
│   ├── database.md
│   ├── layout.md
│   └── roadmap.md
├── database/
│   ├── migrations/          ordered SQL Server scripts
│   └── tests/               transactional and concurrency fixtures
├── backend/
│   ├── Api/                 host, middleware and OpenAPI
│   ├── Modules/             identity, tenants, stock, finder and purchases
│   ├── Infrastructure/      EF Core mappings and hosted workers
│   ├── Integrations/Soap/   XML contracts and supplier mapping
│   └── Tests/               domain and SQL Server integration tests
├── web/
│   ├── src/app/finder/      public search and enquiry status
│   ├── src/app/dashboard/   role-specific staff routes
│   ├── src/app/shared/      API clients and accessible controls
│   └── e2e/                 browser workflows
├── mobile/
│   ├── lib/                 scanner, queue, storage and presentation
│   ├── test/                retry and conflict scenarios
│   └── integration_test/    device workflows
└── deploy/                  HTTPS, health, backups and release checks
```

Keep the public finder and staff dashboard in one Angular workspace with lazy routes. Never ship supplier credentials, private configuration, real business records or device databases. Use SQL scripts as the schema authority and validate EF mappings against those migrations.
