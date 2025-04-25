# Implementation roadmap and pilot gates

> Original design and acceptance targets. See the [implementation guide](../README.md) for current behaviour, verification and release limits.

Each module adds a reproducible test or user journey. Keep the previous release runnable. Publish setup, pinned dependencies and measured results with the code that produces them.

## Stage 1 · Web MVP

1. **Database foundation** — Create the tenant, catalogue, batch, supplier and movement schema. Implement atomic adjustments and retry receipts. Prove rollback, duplicate protection, cross-tenant denial and racing writes on SQL Server.
2. **ASP.NET Core host** — Add EF Core mappings, Identity, account revocation, registration, policy checks, administrator review, scoped queries, rate limits, structured errors and OpenAPI. Use a separate deployment identity for migrations.
3. **Inventory dashboard** — Build Angular login, owner onboarding, invitations, product search, batch entry, count verification, correction history, settings and alerts. Test keyboard navigation and mobile widths.
4. **Public finder** — Add approved business cards, location filtering, price controls, freshness labels, sign-in for enquiries, owner responses and customer status.

Release scenario: register two fictional pharmacies, verify only one, receive three batches from the README example, confirm a count and search by ingredient. The pending pharmacy and private fields stay hidden. Answer an enquiry without changing stock.

## Stage 2 · Mobile

5. Scaffold Flutter, authenticate staff, store credentials securely and cache minimal tenant data. Add scan, manual lookup, new batch entry and movement reasons.
6. Add persistent queue, local provisional totals, automatic reconnect, explicit conflicts, account switching and device-level tests. Encrypt private storage and define offline expiry.

Release scenario: two clients start with five packs. One removes four. The second queues a removal of three offline. Reconnect must show a conflict and preserve one remaining pack. Retrying the accepted UUID cannot deduct stock again.

## Stage 3 · Enterprise operations

7. Add suppliers, clinic needs, purchase lines, delivery tracking, notification inbox and reports. Lock purchase lines during receipt and reject duplicate delivery IDs.
8. Build the SOAP boundary, test supplier, catalogue mapping, outbox leases and fault review. Keep SAP optional until a genuine endpoint exists.
9. Measure search, stock adjustment and reconnect on a disclosed dataset. Warm up, run at multiple client counts and report sample size, latency percentiles, throughput, conflicts, errors, database version and machine specification. Keep offline waiting time separate from server processing.

Release scenario: submit an order for ten packs, receive six then four, replay the second delivery and close. The balance increases exactly ten. A supplier timeout leaves the original order recoverable.

## Stage 4 · Public MVP checklist

- [ ] Review jurisdiction-specific pharmacy, prescription, consumer, price-display and privacy requirements with qualified reviewers. Keep reservations and commerce disabled.
- [ ] Obtain permission from participating businesses. Verify representative, licence, public contact, timezone and correction process. Identify an operator responsible for stale listings.
- [ ] Separate demo and real environments. Without genuine participants, label every surface as demonstration data and disable contact actions to real businesses.
- [ ] Configure HTTPS, secrets, restricted SQL identities, trusted proxy headers, request limits, session rotation and administrator MFA.
- [ ] Run tenant-isolation, expiry-boundary, concurrency, accessibility and restore drills. Confirm sensitive values are absent from logs and analytics.
- [ ] Publish privacy, retention, correction and deletion policies. Test user feedback, issue triage and rapid suspension.
- [ ] Monitor availability, freshness lag, failures, outbox age and storage. Define escalation contacts, rollback version and backup schedule.
- [ ] Start with a small opt-in pilot. Expand only after reviewing incorrect availability reports with pharmacy staff.

No production readiness, partner onboarding, performance or integration outcome should be reported before verification.
