# Technology choices and skills map

> Original design and acceptance targets. See the [implementation guide](../README.md) for current behaviour, verification and release limits.

Target .NET 10 LTS, EF Core 10 and SQL Server 2022. Use a supported Angular release with its compatible Node LTS and TypeScript toolchain. Pin the Flutter stable SDK and dependencies when scaffolding the mobile client. Version choices for clients remain proposals until their builds are verified.

| Skill | Engineering decision | Evidence required before claiming experience |
| --- | --- | --- |
| C# | Typed commands and immutable receipts | Unit tests for adjustment rules |
| Dart | Explicit queue state machine | Restart and retry fixtures |
| Angular | Standalone routed features, reactive forms, signals and shared API services | Keyboard-tested finder and staff workflows |
| ASP.NET Core | Minimal hosting, scoped dependency injection, policies and Problem Details | API integration suite |
| SOAP APIs | Typed XML adapter at supplier boundary | Valid, fault and timeout fixtures |
| Multi-tier architecture | Separate clients, use cases and persistence | Dependency graph and end-to-end request |
| Authentication | Identity password hashing, secure sessions and mobile token rotation | Revocation and expiry tests |
| Authorisation | Resource ownership checks on every private operation | Foreign ID denial |
| Role-based access control | Named policies for owner, employee, buyer and reviewer | Role matrix tests |
| Multi-tenancy | Shared schema and composite ownership keys | Cross-tenant read and write tests |
| Enterprise engineering | Transactional outbox with retries and leases | Recovery after worker interruption |
| Enterprise security and compliance | Least privilege, minimisation and retention | Threat review and deletion exercise |
| Microsoft SQL Server | Rowversion, transaction locks and filtered indexes | SQL Server concurrency harness |
| SQL design | Catalogue, listing, batch and movement separation | DDL and reconciliation queries |
| Entity Framework Core | Scoped filters, projections and parameterised stored procedure calls | SQL inspection and real-provider tests |
| Object-oriented programming | Inventory command handler depends on receipt store and clock interfaces | Isolated business tests |
| REST | Stable response types, pagination, error codes | Generated OpenAPI and example requests |
| Visual Studio Debugger | Conditional breakpoint for a conflicting operation ID | Reproduce two-client race, inspect call stack and record actual findings |
| System integration | Translate supplier IDs and units to catalogue entries | Round-trip contract tests |
| SAP ERP | Optional sandbox adapter behind the supplier interface | Genuine sandbox exchange only |
| Customer delivery | Mobile-first, accessible search and confirmation status | Browser and usability checks |
| Supply chain | Partial deliveries and order-state rules | Over-delivery rejection and closing test |
| Healthcare | Expiry, prescription labels and no substitution | Review product identity and public fields |
| Offline sync | UUID queue and explicit conflict review | Replay after lost response |
| Concurrency | Compare observed rowversion under lock | Two writers, one stale response |
| Transactions | Balance, movement, receipt and audit commit together | Induced failure and rollback |

These are acceptance criteria for engineering evidence. Neither SAP access nor Visual Studio use is assumed.
