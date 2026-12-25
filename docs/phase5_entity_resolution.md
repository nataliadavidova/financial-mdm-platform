# Phase 5 — Entity Resolution and Instrument Crosswalk

## Purpose and boundary

Phase 5 resolves accepted, provider-level instrument observations to stable internal instrument UUIDs. It does not build `master_instrument`, apply attribute survivorship, resolve issuers or listings, or create historical versions. Provider listing rows remain outside the identity workflow.

The synthetic providers expose instrument-level identifiers. A provider instrument identifier is therefore eligible for the instrument crosswalk, but a listing identifier is not silently promoted to an instrument identity.

## Execution order

The workflow has an explicit state boundary:

```mermaid
flowchart LR
    A[dbt Phase 4 staging/intermediate views] --> B[accepted instrument observations]
    B --> C[apply_identity_registry.py]
    C --> D[(identity.instrument_identity_registry)]
    C --> E[(identity.instrument_source_mapping)]
    D --> F[dbt Phase 5 candidate and decision views]
    E --> F
    F --> G[marts.instrument_crosswalk]
    F --> H[matching queue and reconciliation]
```

1. `make dbt-phase4` rebuilds staging and normalization views. It does not write identity state.
2. `make identity-update` opens one PostgreSQL transaction, ensures the database-owned `identity` tables exist, reads accepted normalized observations, and inserts or reuses identities and source mappings. It never deletes or regenerates registry rows.
3. `make dbt-phase5` rebuilds the candidate, decision, queue, reconciliation, and crosswalk projections from the normalized observations and persistent state.

The same ordering is required after a full dbt rebuild. A dbt full-refresh can recreate dbt-owned schemas and tables, but it cannot own or remove the `identity` schema. The registry is a control-state write boundary, not a dbt model.

## Persistent tables

The Python component creates these PostgreSQL tables if they do not exist:

| Table | Grain | Important protections |
|---|---|---|
| `identity.instrument_identity_registry` | One durable identity assignment per accepted canonical ISIN | UUID primary key; unique `identity_key`; unique `isin`; controlled method/status values |
| `identity.instrument_source_mapping` | One confirmed/revoked source-system plus provider-instrument key | UUID primary key; foreign key to registry; unique `(source_system_code, source_instrument_id)`; controlled status/method values |

The registry currently creates identities automatically only for valid normalized ISINs. A source without a valid ISIN can be represented and queued, but this phase does not invent a no-ISIN canonical UUID. A later reviewed workflow can add `reviewed_no_isin` identities under the same persistent boundary.

## Deterministic matching rules

Candidate generation and decisioning follow this order:

1. A confirmed source mapping is preferred when the incoming source key has no contradictory identity evidence.
2. A valid normalized ISIN is matched to the one active registry row with that ISIN.
3. A valid, unseen ISIN is assigned one new UUID by the transaction-safe updater and then mapped to the source key.
4. Missing or invalid ISIN observations may receive exact-issuer/type candidate evidence for review. Similar names or tickers never auto-merge records.
5. Multiple candidates produce `ambiguous`; no candidate or a contradiction produces `unresolved`.

Each accepted source instrument receives exactly one decision row. Candidate IDs and evidence reasons are retained even when the decision does not receive a canonical ID. The crosswalk only populates `matched_instrument_id` for `match_status = 'matched'`.

## dbt model grains

| Model | Materialization | Grain |
|---|---|---|
| `int_registered_instrument_profiles` | view | One distinct registered instrument profile used for review candidates |
| `int_instrument_match_candidates` | view | One accepted provider instrument observation plus one candidate-evidence row, including a no-candidate row |
| `int_instrument_match_decisions` | view | One decision per accepted provider instrument observation |
| `int_instrument_matching_queue` | view | One unresolved or ambiguous accepted provider observation |
| `int_instrument_matching_reconciliation` | view | One aggregate row per decision status and reason |
| `marts.instrument_crosswalk` | table | One crosswalk row per accepted provider instrument observation |

`source_system_code` is used in the Phase 5 operational output because the requested `source_system` master table is not yet materialized. The eventual canonical crosswalk will replace or supplement this with the `source_system_id` foreign key defined in the domain model.

## Expected current run

With the checked-in synthetic seeds and the current database state, Phase 5 produced 35 persistent registry identities, 89 confirmed source mappings, 94 accepted observations, 94 decisions, 94 crosswalk rows, and 5 review-queue rows. The exact values are validation evidence for this seed set, not a design invariant for future data.

The five queue rows include missing or invalid ISIN cases and one accepted Union Rail observation with two same-issuer/type candidates. The companion Union Rail record with no provider instrument identifier is quarantined in Phase 4 and therefore intentionally has no Phase 5 decision or crosswalk row.

## Limitations

- No canonical master tables or golden-record attributes are populated yet.
- Identity creation is ISIN-based; no-ISIN identities require a future reviewed process.
- Listing crosswalks and listing identity resolution are deferred.
- The current conflict check protects confirmed mappings from overwrite, but a richer durable conflict/audit log is deferred.
- The updater reads the current accepted view and is intentionally a small local operational component; scheduling, concurrency locking policy, and production credentials are not implemented.
