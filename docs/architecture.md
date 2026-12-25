# Architecture Overview

## Scope of this architecture

This document describes the target shape of the Financial Instruments Master Data Platform. Phases 5–10 implement the instrument-level identity boundary, crosswalk projections, attribute survivorship, current golden records, lineage, quality gates, a consumer publication boundary, an incremental demonstration, periodic SCD Type 2 history, and a semantic layer while keeping identity state outside rebuildable dbt transformations.

The architecture follows a layered flow: source data is preserved in a raw/staging boundary, normalized into comparable records, checked for source-level quality, resolved into canonical current-state identities, enriched with attribute-level provenance, and checked by canonical data-quality controls. The canonical layer is the contract consumed by downstream analytics.

The MVP uses synthetic providers with explicitly instrument-level identifiers, focuses primarily on equities and bonds, and supports fiat currencies only. Listing crosswalks, advanced fuzzy matching, and full temporal modeling are deferred.

## Logical architecture

```mermaid
flowchart LR
    P1[Provider A]
    P2[Provider B]
    P3[Provider C]

    P1 --> R[Raw source boundary]
    P2 --> R
    P3 --> R

    R --> S[Staging and normalization]
    S --> D0[Pre-identity DQ checks]
    D0 --> M[Match candidates<br/>ISIN first when present]
    M -->|accepted valid ISINs| IA[Controlled identity update]
    IA --> IR[instrument_identity_registry<br/>persistent UUID assignment]
    IA --> XM[instrument_source_mapping<br/>durable confirmed mappings]
    IR --> MD[dbt match decisions]
    XM --> MD
    MD --> C[instrument_crosswalk<br/>matched / unresolved / ambiguous]
    C --> AC[Matched attribute candidates]
    AC --> EL[Eligibility and freshness checks]
    EL --> RK[Attribute ranking and conflict detection]
    RK --> G[Canonical current-state model]
    RK --> AL[attribute_lineage<br/>selected and rejected candidates]
    RK --> PE[Publication exceptions]
    G --> PUB[published_instruments<br/>approved consumer boundary]
    G --> INC[master_instrument_incremental<br/>parallel Phase 8 table]
    FP[Complete current fingerprint scan] --> INC
    INC --> INCQ[Incremental equivalence and registry checks]
    G --> H[dbt snapshot<br/>history.master_instrument_snapshot]
    H --> PIT[Point-in-time current-state query]
    G --> SEM[MetricFlow semantic models]
    C --> SEM
    Q --> SEM
    TS[metricflow_time_spine<br/>technical calendar] --> SEM
    SEM --> MF[MetricFlow query planner]
    MF --> SQL[Generated PostgreSQL SQL]
    D0 --> Q[current_data_quality_issues]
    MD --> Q
    RK --> Q
    PE --> Q

    G --> I[master_issuer]
    G --> N[master_instrument]
    G --> E[master_exchange]
    G --> U[master_currency]
    G --> L[master_listing]

    S -. unmatched/quarantined records do not contribute .-> PE
    SP[attribute_source_priority] --> RK
    SS[source_system] --> C
    SS --> SP
    SS --> AL

    D0 --> D[dq_issues]
    M --> D
    MD --> D
    G --> D
```

## Runtime responsibilities by layer

| Layer | Responsibility | Current implementation boundary |
|---|---|---|
| Source boundary | Preserve provider payloads and source identifiers | Synthetic CSV seeds are loaded to `raw`; provider contracts remain synthetic |
| Staging/normalization | Standardize names, codes, whitespace, dates, and identifier formats | Phase 4 views preserve accepted, duplicate, and quarantined provider rows |
| Matching | Generate and evaluate candidate canonical identities | Phase 5 uses persistent mappings and valid ISINs; name/ticker similarity never auto-merges |
| Crosswalk | Project source-to-canonical resolution state | Rebuildable `marts.instrument_crosswalk` exposes matched, unresolved, and ambiguous rows |
| Golden record | Store current canonical entity attributes | Phase 6 `marts.master_instrument`; issuer/listing identity remains deferred |
| Publication boundary | Expose only approved current golden records | Phase 7 `marts.published_instruments`; publication exceptions are excluded |
| Incremental demonstration | Upsert only affected current instrument rows while retaining full-rebuild authority | Phase 8 `marts.master_instrument_incremental` keyed by `instrument_id`; fingerprint scan is intentionally not optimized CDC |
| Historical golden record | Preserve observed SCD Type 2 versions of the authoritative current golden record | Phase 9 `history.master_instrument_snapshot`; dbt observation intervals are not source-effective-time history |
| Semantic layer | Govern names, grains, dimensions, measures, ratios, and safe query paths | Phase 10 MetricFlow semantic metadata over current Gold relations; generated SQL executes in PostgreSQL |
| Lineage | Explain selected and rejected source values | Phase 6 `marts.attribute_lineage` preserves raw/normalized values and rationale |
| DQ | Surface invalid, missing, conflicting, and unresolved data | Phase 7 `marts.current_data_quality_issues` consolidates current quarantine, queue, conflict, and publication issues |

## Canonical ER diagram

The diagram shows the requested entities and their principal foreign-key relationships. `attribute_lineage` and `dq_issues` use target-specific nullable foreign keys in the physical design; the diagram groups those relationships to keep the ER view readable. The persistent `instrument_identity_registry` is shown separately because it is control state outside the rebuildable dbt model graph.

```mermaid
erDiagram
    SOURCE_SYSTEM {
        uuid source_system_id PK
        text source_system_code UK
        text source_system_name
        boolean is_active
    }

    INSTRUMENT_IDENTITY_REGISTRY {
        uuid instrument_id PK
        text identity_key UK
        text identity_method
        text identity_status
    }

    MASTER_ISSUER {
        uuid issuer_id PK
        char lei UK
        text legal_name
        char country_of_incorporation
        text issuer_status
    }

    MASTER_INSTRUMENT {
        uuid instrument_id PK
        uuid issuer_id FK
        uuid issue_currency_id FK
        char isin UK
        text instrument_name
        text instrument_type
        text instrument_status
    }

    MASTER_EXCHANGE {
        uuid exchange_id PK
        char mic UK
        text exchange_name
        char country_code
        text exchange_status
    }

    MASTER_CURRENCY {
        uuid currency_id PK
        char iso4217_code UK
        text currency_name
        text currency_status
    }

    MASTER_LISTING {
        uuid listing_id PK
        uuid instrument_id FK
        uuid exchange_id FK
        uuid trading_currency_id FK
        text market_segment
        text local_symbol
        boolean is_primary_listing
    }

    INSTRUMENT_CROSSWALK {
        uuid instrument_crosswalk_id PK
        uuid source_system_id FK
        uuid matched_instrument_id FK
        text source_instrument_id
        text match_status
        text match_method
    }

    ATTRIBUTE_SOURCE_PRIORITY {
        uuid attribute_source_priority_id PK
        uuid source_system_id FK
        text entity_type
        text attribute_name
        smallint priority_rank
    }

    ATTRIBUTE_LINEAGE {
        uuid attribute_lineage_id PK
        uuid source_system_id FK
        uuid instrument_id FK
        uuid listing_id FK
        text attribute_name
        text source_record_id
        boolean is_selected
    }

    DQ_ISSUES {
        uuid dq_issue_id PK
        text issue_fingerprint UK
        uuid source_system_id FK
        uuid instrument_id FK
        uuid listing_id FK
        uuid instrument_crosswalk_id FK
        text rule_code
        text source_record_id
        text status
        text severity
    }

    MASTER_ISSUER o|--o{ MASTER_INSTRUMENT : issues
    INSTRUMENT_IDENTITY_REGISTRY ||--o| MASTER_INSTRUMENT : materializes
    INSTRUMENT_IDENTITY_REGISTRY ||--o{ INSTRUMENT_SOURCE_MAPPING : anchors
    SOURCE_SYSTEM ||--o{ INSTRUMENT_SOURCE_MAPPING : scopes
    MASTER_CURRENCY o|--o{ MASTER_INSTRUMENT : denominates
    MASTER_INSTRUMENT ||--o{ MASTER_LISTING : has
    MASTER_EXCHANGE ||--o{ MASTER_LISTING : hosts
    MASTER_CURRENCY ||--o{ MASTER_LISTING : trades_in
    SOURCE_SYSTEM ||--o{ INSTRUMENT_CROSSWALK : supplies
    MASTER_INSTRUMENT o|--o{ INSTRUMENT_CROSSWALK : resolves_to
    SOURCE_SYSTEM ||--o{ ATTRIBUTE_SOURCE_PRIORITY : participates_in
    SOURCE_SYSTEM ||--o{ ATTRIBUTE_LINEAGE : contributes
    MASTER_INSTRUMENT o|--o{ ATTRIBUTE_LINEAGE : can_be_target
    MASTER_LISTING o|--o{ ATTRIBUTE_LINEAGE : can_be_target
    SOURCE_SYSTEM o|--o{ DQ_ISSUES : context
    MASTER_INSTRUMENT o|--o{ DQ_ISSUES : can_have
    MASTER_LISTING o|--o{ DQ_ISSUES : can_have
    INSTRUMENT_CROSSWALK o|--o{ DQ_ISSUES : can_have

    INSTRUMENT_SOURCE_MAPPING {
        uuid mapping_id PK
        text source_system_code
        text source_instrument_id
        uuid instrument_id FK
        text mapping_status
    }
```

The ER notation uses `o|` on optional sides to indicate that an instrument may have no issuer, a crosswalk may be unresolved, and lineage/DQ targets are represented through target-specific nullable FKs. For canonical/crosswalk DQ issues, exactly one of six target FKs is populated. For a pre-entity `source_record` issue, none is populated and `source_system_id` plus `source_record_id` identify the source observation. The physical check constraints described in the domain model enforce these alternatives.

## Identity and matching flow

```mermaid
flowchart TD
    A[Source instrument record] --> B{Valid normalized ISIN?}
    B -- yes --> C{Exactly one canonical ISIN match?}
    C -- yes --> D{Registry identity exists?}
    C -- no --> E{Other reviewed evidence?}
    B -- no --> E
    D -- yes --> F[Reuse registry instrument_id]
    D -- no --> G[Create registry identity and assign UUID]
    E -- one approved candidate --> H{Registry identity exists?}
    H -- yes --> I[Reuse registry instrument_id]
    H -- no --> J[Create registry identity and assign UUID]
    E -- none --> U[unresolved]
    E -- multiple plausible candidates --> K[ambiguous]
    F --> L[matched_instrument_id populated]
    G --> L
    I --> L
    J --> L
    G -. persistent state .-> R[instrument_identity_registry]
    J -. persistent state .-> R
    L --> M[Initial/current canonical instrument can be materialized]
    U --> O[No golden instrument assignment]
    K --> O
    E --> N[Pre-identity DQ may be recorded]
    N --> P[DQ issue for source_record]
    O --> P
    P --> Q[Review queue]
```

When a validated identity has no registry match, the identity-assignment process creates the persistent registry row and assigns the UUID before rebuildable dbt transformations materialize the initial canonical instrument. The design intentionally does not create a placeholder master instrument for an unresolved or ambiguous source record.

## Persistent state versus rebuildable transformations

```mermaid
flowchart LR
    A[Validated identity evidence] --> B[Controlled identity-assignment process]
    B --> R[(instrument_identity_registry)]
    R --> C[dbt staging/intermediate models]
    C --> D[dbt current-state marts]
    D --> E[master_instrument]
    D --> F[instrument_crosswalk]
    D --> G[attribute_lineage]
    R -. never dropped by dbt run/full-refresh .-> R
```

The registry is the durable identity boundary. A full dbt rebuild may recreate schemas and materializations downstream of the registry, but it must not regenerate UUIDs or delete registry state. Initial identity creation is therefore an explicit pre-dbt or controlled operational step. The local implementation grants dbt read access to the registry through dbt sources while keeping registry lifecycle outside the dbt model graph.

## Phase 5 execution contract

The implemented order is:

```mermaid
sequenceDiagram
    participant D as dbt Phase 4
    participant P as PostgreSQL identity updater
    participant I as identity schema
    participant M as dbt Phase 5

    D->>D: Rebuild accepted normalized observations
    D-->>P: Read accepted provider instrument grain
    P->>I: One transaction: create/reuse UUIDs and mappings
    P-->>M: Commit durable state
    M->>I: Read registry and confirmed mappings
    M->>M: Build candidates, decisions, queue, reconciliation
    M->>M: Materialize rebuildable instrument_crosswalk
```

`apply_identity_registry.py` owns `identity.instrument_identity_registry` and `identity.instrument_source_mapping`; dbt owns only the projections under `analytics` and `marts`. The identity transaction is idempotent: an existing confirmed source mapping is updated only for observation metadata, while a conflicting incoming valid ISIN is counted as a conflict and is not overwritten. Unique constraints on registry ISIN and source keys provide database-level protection in addition to dbt tests.

Phase 4 quarantines records that cannot participate in the accepted provider-instrument grain, such as missing external identifiers or unmapped classifications. Those records can still be investigated through the normalization quarantine views but do not receive a Phase 5 crosswalk row. Accepted records with missing or invalid ISINs do receive a decision and, when appropriate, candidate evidence; they remain unresolved or ambiguous without a fabricated UUID.

The Phase 5 crosswalk retains `source_system_code` as the provider-facing key for this MVP, while Phase 6 materializes `marts.source_system` and uses its UUID in source-facing reference and lineage outputs. This is an explicit compatibility boundary, not a second source-system identity scheme.

## Phase 6 execution contract

After the Phase 5 identity update commits, dbt rebuilds survivorship views and consumer-facing tables in dependency order:

```mermaid
sequenceDiagram
    participant I as identity schema
    participant M as dbt matching projections
    participant S as dbt survivorship views
    participant G as dbt golden marts

    I-->>M: Read stable registry and confirmed mappings
    M->>M: Build matched decisions and instrument crosswalk
    M-->>S: Pass only matched provider observations
    S->>S: Evaluate validity, freshness, priority, and conflicts
    S-->>G: Pass winners, exceptions, and all candidate lineage
    G->>G: Materialize current golden records, lineage, exceptions
```

`master_instrument` uses the UUID already assigned in `identity.instrument_identity_registry`; no dbt model creates a UUID. A full-refresh can recreate `analytics` and `marts` relations, but the identity transaction remains outside dbt and the registry is never dropped by the Phase 9 target.

## Phase 7 quality gates and publication boundary

The final MVP sequence is:

```mermaid
sequenceDiagram
    participant N as dbt staging/normalization
    participant I as identity updater
    participant X as dbt matching/crosswalk
    participant G as dbt golden/survivorship
    participant Q as dbt quality gates
    participant C as consumer

    N->>N: Build accepted, duplicate, and quarantine views
    N-->>I: Accepted provider instrument observations
    I->>I: Commit/reuse persistent UUIDs and source mappings
    I-->>X: Read durable identity state
    X->>X: Build candidates, decisions, and instrument_crosswalk
    X-->>G: Matched observations only
    G->>G: Build complete master_instrument and lineage
    G->>G: Build publication exceptions
    G->>Q: Build current_data_quality_issues
    G->>C: Build published_instruments from publication_status = published
    Q->>Q: Run contracts, invariants, and reconciliation tests
```

`master_instrument` is the complete current golden-record dataset. It retains every registered instrument that received a current golden-record row, including rows with `publication_status = 'publication_exception'`. `published_instruments` is an explicit consumer-facing projection and contains only approved rows. The two models have the same instrument-level identity but intentionally different row sets.

The Phase 7 contracts are enforced on `master_instrument`, `instrument_crosswalk`, and `published_instruments`. Contracts validate the model interface and adapter-supported PostgreSQL types. dbt data tests validate business invariants such as crosswalk status/FK consistency, one-to-one selected lineage, publication exclusion, scenario outcomes, and registry reconciliation. PostgreSQL primary keys, unique constraints, foreign keys, and checks protect persistent identity state and any database-owned structural rules. Reconciliation queries compare independently derived counts and mappings; none of these layers is a substitute for the others.

`current_data_quality_issues` is a current, queryable union of Phase 4 instrument/listing quarantine, Phase 5 unresolved/ambiguous matching, Phase 6 survivorship conflicts, and Phase 6 publication exceptions. It deliberately does not provide issue status history, ownership, remediation events, or an incident workflow.

Failure semantics are intentionally modest. The identity update is one database transaction for its own registry and mapping changes, but it is a separate command from dbt. A dbt build can replace earlier relations before a later model or test fails, and later nodes may be skipped. There is no implemented or verified transaction spanning identity updates, all dbt models, tests, and consumer publication, and no automatic rollback of a prior published table. Operators must inspect the failing stage and rerun the documented sequence after correction.

## Phase 8 incremental golden-record demonstration

```mermaid
sequenceDiagram
    participant U as Upstream full-rebuild models
    participant F as Fingerprint scan
    participant T as Prior incremental table
    participant I as Incremental model
    participant V as Validation

    U->>U: Rebuild current candidates and master_instrument
    U->>F: Current source, matching, rules, and freshness state
    F->>F: Compare complete current fingerprints with T
    F-->>I: Affected instrument IDs
    T-->>I: Unchanged rows and prior fingerprints
    I->>I: delete+insert affected rows by instrument_id
    I->>I: Delete target-only identities after source withdrawal
    I-->>V: Parallel incremental golden records
    V->>V: Compare business fields with master_instrument and registry UUIDs
```

`marts.master_instrument` remains the authoritative full-rebuild output. `marts.master_instrument_incremental` is a parallel demonstration table with one row per current canonical instrument plus `input_fingerprint` metadata. It uses the PostgreSQL adapter's supported `delete+insert` strategy with `instrument_id` as the unique key and `on_schema_change = fail` because the model has an enforced contract. A post-hook removes target rows that no longer exist in the current full golden relation, preventing stale rows after complete source withdrawal.

The fingerprint includes matched source-row hashes and observed values, current matching decisions, active attribute-priority and freshness rules, and normalization configuration including the reference timestamp. This detects new registry identities, changed observations, source-record withdrawal, matching changes, survivorship configuration changes, and freshness expiration. It is an explicit complete-state comparison, not optimized production CDC. The affected-row CTE recalculates from the current `master_instrument`, which itself is produced from all current eligible candidates; a changed observation therefore cannot cause a partial one-observation survivorship result.

The execution order for a demonstration batch is:

```text
1. Rebuild staging through the validated full golden graph.
2. Rebuild the current fingerprint view.
3. Run master_instrument_incremental without --full-refresh.
4. Run Phase 8 equivalence, publication, and registry tests.
```

For recovery, run `dbt run --full-refresh --select path:models/incremental` after the upstream full rebuild. The incremental relation is not a replacement for the full model and no cross-model transaction or automatic rollback is claimed. In the controlled validation, single-observation update, withdrawal, and freshness scenarios affected one identity; a global priority-rule change affected all 35 identities because the rule fingerprint is intentionally global; no-change replay affected zero. These are affected-row counts, not end-to-end runtime savings, because the MVP still rebuilds upstream relations and scans all current fingerprints.

## Phase 9 historical golden records

```mermaid
sequenceDiagram
    participant G as Authoritative master_instrument
    participant S as dbt snapshot
    participant H as history.master_instrument_snapshot
    participant P as Point-in-time consumer

    G->>S: Observe current business attributes
    S->>S: Check instrument_id and configured business columns
    S->>H: Close changed version and insert new SCD2 version
    S->>H: Leave unchanged versions untouched on replay
    H-->>P: Select version valid at requested observation time
```

The snapshot uses `instrument_id` as `unique_key` and the `check` strategy. It tracks issuer, ISIN, name, type, issue currency, maturity, instrument status, publication status, and publication exception reason. Operational timestamps from the current model are excluded from both the snapshot projection and change checks. `dbt_valid_from` is the time dbt observed the row; `dbt_valid_to` closes that observed version when a later run detects a change or hard delete. These values are not provider effective dates.

Example point-in-time query:

```sql
select instrument_id, isin, instrument_name, publication_status,
       dbt_valid_from, dbt_valid_to
from history.master_instrument_snapshot
where instrument_id = :instrument_id
  and dbt_valid_from <= :as_of_observation_time
  and (dbt_valid_to > :as_of_observation_time or dbt_valid_to is null);
```

The snapshot is periodic observation history, not event-time history. A provider change that occurs and is corrected between snapshot runs may never be captured; the validity boundary reflects scheduler/dbt execution time and clock behavior. Snapshot frequency, late-arriving data, hard deletes, and manual reruns therefore affect historical completeness. SCD2 history is separate from the persistent identity registry: snapshots preserve the same UUID and never assign identities.

## Phase 10 semantic layer

```mermaid
flowchart LR
    G[marts.master_instrument<br/>complete current golden set] --> S1[Semantic model: master_instrument]
    C[marts.instrument_crosswalk<br/>one row per provider mapping] --> S2[Semantic model: instrument_crosswalk]
    Q[marts.current_data_quality_issues<br/>current issue rows] --> S3[Semantic model: current_data_quality_issues]
    T[marts.metricflow_time_spine<br/>technical day calendar] -. validator dependency .-> S1
    S1 --> M[MetricFlow metrics]
    S2 --> M
    S3 --> M
    M --> P[MetricFlow query planner]
    P --> SQL[Generated SQL]
    SQL --> PG[(PostgreSQL)]
```

Phase 10 uses semantic models as a governed description of existing relations, not as a replacement for dbt SQL models. Entities describe keys and possible join paths; categorical dimensions describe valid grouping/filtering attributes; measures describe aggregation at a declared relation grain; metrics expose reusable business calculations. The current metrics deliberately avoid time grouping because `updated_at` is a deterministic project reference/as-of timestamp, not a provider effective timestamp. It exists only as a documented technical time dimension because dbt 1.11/MetricFlow requires a day-grain time spine and aggregation time dimension.

The crosswalk model exposes a foreign `instrument` entity, but crosswalk rows are one-to-many relative to instruments and unresolved rows have no canonical UUID. Phase 10 therefore demonstrates compatible multiple metrics within one semantic model rather than forcing a cross-model join that could fan out or silently exclude unresolved mappings. A future design can add safe aggregate-aware joins when the business question and grain support them.

The reproducible execution order is: keep the persistent identity registry and current Gold relations intact; build the technical time spine; run `dbt parse` and `dbt compile`; run `mf validate-configs`; execute `mf query`; reconcile results with direct PostgreSQL SQL. MetricFlow does not write the registry, current golden records, crosswalk, or snapshot history.

## Survivorship and lineage flow

```mermaid
flowchart LR
    A[Normalized source attributes] --> B[Group by canonical identity and attribute]
    B --> C[Remove invalid or stale candidates]
    C --> D[Apply attribute_source_priority]
    D --> E[Select current value]
    E --> F[Write canonical entity]
    E --> G[Write selected attribute_lineage]
    C --> H[Write candidate lineage where useful]
    B --> I[Conflict or completeness checks]
    I --> J[dq_issues]
```

Priorities are per attribute, not per provider overall. For example, one provider may win `instrument_name` while another wins `issue_currency_code` after the preferred provider supplies a blank. Candidates are first checked for attribute validity and configured freshness; deterministic ordering then uses priority rank, source update timestamp, source record ID, and source-row hash. Critical valid-value conflicts, such as conflicting issue currencies, withhold publication and remain visible in `instrument_publication_exceptions`.

## Current-state versus history boundary

```mermaid
flowchart TB
    S[Source observations] --> R[Raw/staging history - future phase]
    R --> C[Current canonical tables]
    C --> L[Current attribute lineage]
    C --> D[DQ issue lifecycle history]
    R -. source-effective-time history remains separate .-> H[Phase 9 dbt snapshot]
```

Current canonical tables may be updated as new source observations are mastered. Phase 9 provides periodic observation history through `history.master_instrument_snapshot`, but it does not promise source-effective-time reconstruction. The snapshot is intentionally separate from the current tables and identity registry; the registry is persistent identity state, not full temporal history.

## Constraint and test boundary

Database-enforced constraints protect structural invariants: primary keys, foreign keys, `NOT NULL`, natural-key uniqueness, match-status/FK consistency, exactly-one-target rules, confidence ranges, and target-aware partial unique indexes. These constraints remain true regardless of which transformation tool writes the relation.

dbt tests protect model semantics: valid ISIN check digits, ISO code validity, source completeness/freshness, unique ISIN resolution, cross-source conflicts, priority coverage, survivorship behavior, selected-lineage completeness, and pre-identity DQ issue semantics. dbt tests should fail a build or alert reviewers; they should not be the only protection for relational integrity.

## Architectural risks and deferred decisions

- The MVP assumes provider identifiers are explicitly instrument-level. Listing crosswalks are deferred rather than inferred.
- Initial canonical instrument creation requires a validated identity and a persistent registry assignment; dbt transformations do not generate durable identity state.
- Polymorphic target FKs in lineage and DQ simplify the requested table set but require explicit check constraints and target-aware indexes.
- ISIN collisions, invalid check digits, reused identifiers, or provider errors must become DQ exceptions rather than automatic matches.
- Static source priority is transparent but does not cover every freshness, completeness, or asset-class-specific policy.
- Phase 9 snapshot rows provide periodic observation history, but not audit-grade source-effective-time reconstruction or event-complete history.
