# ADR 001: Canonical Data Model for Financial Instruments

- **Status:** Accepted; Phase 9 implementation extension
- **Date:** 2026-12-18
- **Decision owners:** Project team

## Context

Three synthetic financial-data providers expose overlapping reference and master data. Their identifiers, naming conventions, completeness, and notion of an “instrument” may differ. The project needs a small canonical model that demonstrates MDM concepts without prematurely building a full security master or event-sourced platform.

The model must support golden records, stable internal identities, multiple exchange listings, optional ISINs, unresolved and ambiguous matches, attribute-level survivorship, source provenance, and quality exceptions. It must also make clear which tables represent current state, which represent operational history, and which identity state must survive dbt rebuilds.

## Decision

Adopt a normalized canonical relational model with the following characteristics:

1. **Separate instrument from listing.** `master_instrument` represents the security/economic entity. `master_listing` represents its venue-specific representation and owns exchange, market segment, local symbol, and trading currency.
2. **Separate issuer from instrument.** `master_issuer` owns issuer identity and legal attributes; instruments reference an issuer optionally.
3. **Persist identity assignment outside dbt.** A persistent `instrument_identity_registry` owns the durable mapping from validated identity keys to assigned `instrument_id` UUIDs. dbt transformations read this state and may be rebuilt, but must not regenerate or delete it.
4. **Create canonical instruments for validated new identities.** If a normalized, validated instrument identity has no registry match, a controlled identity-assignment process creates a registry row and assigns a new UUID before dbt materializes the initial `master_instrument`. Unresolved or ambiguous observations receive no placeholder UUID.
5. **Use internal UUID surrogates.** Every canonical entity and control table receives a stable internal UUID primary key. Provider identifiers remain opaque source data and do not become primary keys.
6. **Use strong optional natural keys.** LEI, ISIN, MIC, and ISO 4217 code are unique when present and valid. No weak name-based composite is promoted to a universal identity key.
7. **Make matching state explicit.** `instrument_crosswalk` has one row per synthetic provider's explicitly instrument-level identifier and allows `matched`, `unresolved`, `ambiguous`, and `rejected` outcomes. Only matched rows reference a canonical instrument.
8. **Use ISIN as the MVP match anchor.** A valid, normalized ISIN can produce an automatic match only when it resolves to exactly one canonical instrument. Non-ISIN records remain valid candidates; they require reviewed deterministic evidence and are limited primarily to equities and bonds in the MVP.
9. **Configure survivorship by attribute.** `attribute_source_priority` stores a source order for each entity attribute. It does not choose one provider for an entire entity.
10. **Preserve attribute-level provenance.** `attribute_lineage` records the canonical target, attribute, source system, source record, source field, optional observed value, and selection state.
11. **Keep DQ issues explicit and pre-entity capable.** `dq_issues` supports canonical targets, crosswalk rows, and source-record issues with no canonical target yet. A source-record issue requires source context and can exist before identity assignment or crosswalk materialization.
12. **Keep the MVP canonical layer current-state oriented.** Canonical, crosswalk, priority, and lineage rows represent current state. DQ issue lifecycles and the persistent identity registry retain operational state; a separate periodic golden-record snapshot may provide observed history without turning every canonical table into an event-sourced model.
13. **Separate identity state from dbt rebuilds.** The Phase 5 PostgreSQL `identity` schema is database-owned control state. `apply_identity_registry.py` updates it transactionally from accepted Phase 4 observations; dbt reads it as a source and materializes rebuildable matching projections.
14. **Make the Phase 5 matching order explicit.** Reuse a confirmed source mapping when identity evidence is consistent, then use a valid normalized ISIN, then create a new registry UUID for an eligible unseen valid ISIN. Missing/invalid ISINs, multiple candidates, and contradictory identifiers remain explicitly unresolved or ambiguous.
15. **Do not fabricate IDs for review records.** Candidate UUIDs and reasons may be retained for an unresolved or ambiguous record, but `instrument_crosswalk.matched_instrument_id` is populated only for a matched decision.
16. **Build golden records only from matched candidates.** Phase 6 unpivots matched provider observations into attribute candidates; unresolved and ambiguous crosswalk rows are excluded before survivorship.
17. **Make survivorship rules data-driven and attribute-specific.** The MVP stores provider priority, freshness window, criticality, null policy, and validity rule in `attribute_source_priority`. Candidates are evaluated for validity and freshness before deterministic ranking by priority, update timestamp, source record ID, and source row hash.
18. **Publish exceptions instead of inventing critical values.** A critical conflict, or a missing required current value, produces a `publication_exception` row. The golden row retains the persistent UUID but leaves the affected value null; published rows satisfy required-attribute tests.
19. **Persist full candidate lineage.** `attribute_lineage` retains selected and rejected candidates, raw and normalized values, source record/field, source timestamp, applied rule, rank, and rationale. Exactly one selected contribution is permitted for each selected attribute.
20. **Enforce contracts on principal outputs.** The current `master_instrument`, `instrument_crosswalk`, and `published_instruments` dbt models declare enforced contracts using the actual PostgreSQL output types. Contracts protect the consumer-facing interface; they do not replace semantic tests or database constraints.
21. **Separate complete golden records from approved publication.** `master_instrument` retains the complete current golden dataset, including publication exceptions. `published_instruments` is an explicit table built only from rows with `publication_status = 'published'`, so blocked instruments cannot enter the consumer-facing boundary through an implicit convention.
22. **Consolidate current quality issues without adding incident history.** `current_data_quality_issues` unions quarantine, matching, survivorship, and publication exceptions into a queryable current view of quality state. Full issue lifecycle history, ownership, and remediation events remain deferred.
23. **Keep multi-step failure semantics explicit.** The identity transaction is isolated from dbt rebuilds. The project does not claim atomic publication or automatic rollback across the identity updater, dbt models, and tests; a later failure requires operator inspection and rerun.
24. **Keep incremental golden records parallel to the full rebuild.** `master_instrument` remains authoritative. Phase 8 adds `master_instrument_incremental` keyed by persistent `instrument_id`, using PostgreSQL `delete+insert` and an explicit post-hook for target-only withdrawals.
25. **Use complete-state fingerprints for the MVP demonstration.** A current fingerprint combines observations, matching decisions, survivorship rules, and freshness configuration. It detects affected identities without pretending to be optimized CDC. Affected rows take the current full golden result so all eligible observations still participate in survivorship.
26. **Make full-refresh recovery explicit.** A failed or suspect incremental relation is recovered by rebuilding upstream current-state models and running `dbt run --full-refresh --select path:models/incremental`. No atomic cross-model rollback is claimed.
27. **Historize the authoritative instrument golden record with a snapshot.** Phase 9 adds `history.master_instrument_snapshot` using `instrument_id` as `unique_key` and dbt's `check` strategy. It tracks business attributes and `publication_status` while excluding operational timestamps.
28. **Treat snapshot validity as observation time.** `dbt_valid_from` and `dbt_valid_to` represent periodic dbt observations, not source-effective dates. The snapshot preserves persistent UUIDs but does not assign or retire identities.

## Model shape

```mermaid
flowchart LR
    SS[source_system] --> X[instrument_crosswalk]
    X -->|matched only| MI[master_instrument]
    IR[instrument_identity_registry] --> MI
    IS[master_issuer] --> MI
    MC[master_currency] --> MI
    MI --> ML[master_listing]
    ME[master_exchange] --> ML
    MC --> ML
    SS --> ASP[attribute_source_priority]
    ASP --> GR[golden-record selection]
    GR --> MI
    GR --> ML
    GR --> AL[attribute_lineage]
    MI --> DQ[dq_issues]
    ML --> DQ
    X --> DQ
```

## Alternatives considered

### One wide canonical instrument table containing exchange columns

Rejected. It cannot represent multiple listings without repeating instrument attributes or adding a fixed number of exchange slots. It also encourages venue-specific symbols and trading currencies to be placed at the wrong grain.

### Provider IDs as canonical primary keys

Rejected. Provider IDs are scoped to a source, may change, and can disagree across providers. Using them as canonical keys would make merges and provider replacement unsafe.

### Require ISIN for every instrument

Rejected. ISIN is valuable but not universal across all instrument types and provider records. Requiring it would make the model unable to represent legitimate no-ISIN instruments and would encourage fabricated identities.

### Force every source record to a golden instrument

Rejected. Unresolved and ambiguous records are important MDM outcomes. A nullable match FK plus explicit status protects the canonical layer from false positives.

### A fully temporal model for every table

Deferred. Temporal history is valuable, but adding effective dates and version semantics to every entity before source behavior is known would increase complexity and blur the current-state contract. Raw/staging history and a targeted history design can be added later.

### Separate lineage and DQ tables for each entity type

Deferred. Separate tables would provide cleaner foreign keys but multiply the schema and query surface. The requested MVP uses target-specific nullable FKs in two shared tables, with exactly-one-target checks and target-aware indexes.

### Let dbt own UUID generation

Rejected. A dbt full-refresh or rebuild is allowed to recreate downstream projections and must be reproducible. If dbt generated canonical UUIDs from row order or transformation output, identifiers could change after source ordering, matching, or model changes. Durable identity assignment belongs in the persistent registry.

### Store the identity registry as a dbt model

Rejected. A dbt model is rebuildable by design; using it for identity state would allow a full-refresh to replace UUID assignments or erase reviewed mappings. Phase 5 creates `identity.instrument_identity_registry` and `identity.instrument_source_mapping` outside the dbt graph and exposes them to dbt as read-only sources.

## Consequences

### Positive

- Multiple listings and listing-specific attributes are represented naturally.
- Canonical IDs remain stable when a provider is replaced or a source ID changes.
- Matching uncertainty is visible rather than hidden in a guessed golden record.
- Attribute-level priorities and lineage make survivorship explainable.
- The model is small enough to implement incrementally with PostgreSQL and dbt.

### Negative or accepted trade-offs

- `attribute_lineage` and `dq_issues` have polymorphic target columns, which require check constraints and careful indexes.
- A static priority rank does not model freshness, completeness, conditional exceptions, or asset-class-specific rules.
- Current-state master rows do not reconstruct source-effective history; the Phase 9 snapshot provides only periodic observation-time versions.
- The MVP assumes provider identifiers are explicitly instrument-level; listing crosswalks are intentionally deferred.
- Optional natural keys and no-ISIN matching require review workflows and DQ rules; the schema alone cannot prove identity.

## Assumptions

- The three providers can be registered as distinct logical `source_system` records.
- Provider instrument IDs are stable within a source for the current project horizon and can be stored as text.
- Provider instrument IDs are explicitly instrument-level for the MVP; listing identifiers are out of scope.
- The identity registry is persistent database-owned state and is not managed as a dbt model.
- The Phase 5 identity updater runs after Phase 4 accepted observations and before Phase 5 candidate/decision projections.
- The Phase 5 operational crosswalk temporarily uses `source_system_code`; the eventual canonical implementation will use `source_system_id` after the requested source-system master table is materialized.
- A normalized valid ISIN is unique within the canonical instrument universe.
- One current listing is uniquely described by instrument, exchange, market segment, and trading currency for the MVP.
- A source contribution can be identified by source system, source record ID, and source attribute name.
- Current primary-listing uniqueness is globally one per instrument for the MVP.
- PostgreSQL supports the required UUID, JSONB, check, unique, and partial-index mechanisms in the later implementation.

## Open questions requiring discussion

1. What exact validated no-ISIN identity evidence is sufficient to create an equity or bond registry row?
2. Should a canonical instrument be allowed to have multiple current primary listings, for example by region or asset class?
3. Which equity and bond attributes are mandatory for the demonstration dataset?
4. Should issuer matching and issuer crosswalks be first-class in a later phase, or is issuer assignment derived only through instrument records for this project?
5. What source freshness and completeness rules should override a simple priority rank?
6. Is current-state lineage sufficient for the portfolio demonstration, or is point-in-time lineage required? Phase 9 history currently covers the golden instrument row, not lineage versions.
7. Should non-ISO currencies or non-fiat assets remain out of scope after the MVP?

## Review result and known weaknesses

The design review found no intentional cardinality that conflicts with the stated requirements. The main weaknesses are known boundaries rather than hidden inconsistencies:

- The MVP depends on providers honoring the explicitly instrument-level identifier contract; listing-level identifiers are not handled.
- The persistent identity registry introduces an operational write boundary that must be concurrency-safe and reviewed in a later implementation phase.
- `market_segment` is a lightweight discriminator, not a full venue hierarchy.
- Polymorphic target FKs are less elegant than entity-specific lineage/DQ tables but retain enforceable foreign keys within the requested table set.
- Static source priorities can produce a less complete value when the preferred source is stale or null; later survivorship logic must add completeness/freshness behavior.
- Without effective dates, the canonical layer cannot answer historical “what was the golden record on date X?” questions.
- Natural identifiers such as ISIN and LEI are treated as strong signals, not infallible truth; validation and conflict handling remain essential.
- The current identity updater creates new registry identities only from valid ISINs. No-ISIN identities remain in review until a separately approved evidence policy is implemented.
- The Phase 5 matching output is an instrument crosswalk only. Listing crosswalks, issuer resolution, and survivorship are intentionally not inferred from the current candidate evidence.

## Constraint and test boundary

Database constraints enforce structural integrity: primary keys, foreign keys, `NOT NULL`, natural-key uniqueness, match-state consistency, exactly-one-target rules for canonical/crosswalk DQ issues, source-record requirements for pre-entity DQ issues, and valid numeric ranges. dbt data tests enforce model semantics such as identifier validity, source completeness, priority coverage, survivorship outcomes, and lineage completeness. The two layers are complementary; a dbt test must not be treated as a replacement for a database constraint.

These weaknesses are documented and are not addressed by implementing future phases early.
