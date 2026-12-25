# Phase 7 — MVP Quality Gates and Publication Boundary

Phase 7 adds a focused control layer around current-state outputs. It provides explicit quality and publication checks without implementing production orchestration.

## Output contracts and grains

The following dbt models use enforced contracts with PostgreSQL-compatible declared types:

| Model | Grain | Purpose |
|---|---|---|
| `marts.master_instrument` | One row per registered canonical instrument | Complete current golden-record dataset, including publication exceptions |
| `marts.instrument_crosswalk` | One row per accepted provider instrument observation | Current source-to-canonical match decision; only `matched` rows have a canonical UUID |
| `marts.published_instruments` | One row per approved canonical instrument | Consumer-facing subset of the current golden records |

The contract checks the relation interface—column names, presence, and adapter-supported PostgreSQL types. It does not prove that an instrument is correctly matched or that a source won the right attribute. Those are semantic dbt tests and reconciliation checks.

## Complete golden records versus approved publication

`master_instrument` is complete with respect to the current registered identity set. It includes rows withheld from consumption when a critical survivorship conflict or required-attribute exception exists. `published_instruments` is deliberately explicit:

```sql
where publication_status = 'published'
```

The published model does not generate identities, repair exceptions, or contribute attributes. In the current synthetic run, `master_instrument` contains 35 rows and `published_instruments` contains 31; four rows remain publication exceptions.

## Current quality issue output

`marts.current_data_quality_issues` consolidates current records from:

- instrument and listing quarantine;
- unresolved and ambiguous matching queue entries;
- survivorship conflicts, with criticality preserved; and
- publication exceptions.

Each row has a stable fingerprint for the current run, issue type, severity, blocking flag, source context where available, canonical instrument where available, a reason, and a rule code. This is not an incident ledger: it has no lifecycle status, owner, remediation history, or event timestamps beyond the source observation/update timestamp.

## Protection layers

| Layer | Protects | Examples |
|---|---|---|
| PostgreSQL constraints | Structural database integrity | Persistent UUID primary keys, unique ISIN/source mappings, foreign keys, match-state checks |
| dbt contracts | Model interface | Declared columns and PostgreSQL types on the three principal outputs |
| dbt data tests | Business invariants | Crosswalk FK/status consistency, selected-lineage uniqueness, publication exclusion, scenario outcomes |
| Reconciliation queries | Independent population balance | Registry vs golden records, matched crosswalk vs registry, published rows vs approved golden rows, queue outcomes |

Expected synthetic source anomalies are retained as data and issue rows. They do not fail the entire valid-data pipeline unless an output invariant is violated.

## Final MVP execution sequence

```text
1. Build staging and normalization models.
2. Run the identity updater; it commits/reuses persistent registry UUIDs and confirmed source mappings in its own transaction.
3. Build matching models and the instrument crosswalk.
4. Build survivorship candidates, complete current golden records, lineage, and publication exceptions.
5. Build the current DQ issue union and the approved published-instruments table.
6. Run contracts, semantic tests, and reconciliation queries.
```

The convenience command is:

```bash
make dbt-phase7
```

This command does not delete the PostgreSQL volume. A controlled dbt `--full-refresh` can rebuild downstream relations, but it cannot recreate or delete the identity registry because that schema is outside the dbt model graph.

## Failure behavior

The identity update is transaction-safe for its own database changes. The full sequence is not one transaction: dbt may materialize earlier models before a later model or test fails, and later nodes can be skipped. A failed test does not automatically restore a prior table version. No transactional publication or automatic rollback across the identity updater and dbt has been implemented or verified. After a failure, inspect the failing stage, correct the cause, rerun the documented sequence, and re-run reconciliations before consuming the published table.

## Fault-injection evidence

The Phase 7 validation uses isolated, reversible mutations against rebuildable `marts` tables and restores each case with the normal Phase 7 rebuild. The critical checks are:

1. Duplicate canonical identity: insert a duplicate golden row and run the instrument identity uniqueness test.
2. Invalid crosswalk mapping: point a matched crosswalk row at a UUID absent from the registry and run the crosswalk registry-FK test.
3. Incorrect survivorship: alter a golden value without changing lineage and run the golden-lineage consistency test.
4. Blocked publication: insert a known publication exception into `published_instruments` and run the publication-exclusion test.

The expected outcome is a failing test for each mutation, followed by a successful rebuild and unchanged persistent identity mappings. These mutations are not part of the project data.

## Known limitations

- The publication table is a rebuildable dbt table, not a transactional hand-off to downstream systems.
- Current DQ output has no lifecycle history or remediation workflow.
- Contracts do not validate business meaning, identity correctness, or freshness.
- The MVP still defers issuer and listing identity resolution, temporal history, incremental processing, orchestration, dashboards, and advanced fuzzy matching.
- Fault injection demonstrates test sensitivity for selected controls; it is not exhaustive mutation testing.
