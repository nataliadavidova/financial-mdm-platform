# Financial Master Data Management Platform

An independent Analytics Engineering and Data Engineering portfolio project for financial instrument master data. Synthetic datasets demonstrate realistic integration challenges without exposing proprietary, confidential, or commercially sensitive information. This is a portfolio implementation, not a commercial production deployment.

The platform will consolidate reference and master data from three synthetic external providers into reliable canonical entities. It will demonstrate golden-record construction, source identifier crosswalks, attribute-level survivorship, lineage, and data-quality controls using PostgreSQL, dbt Core, dbt-postgres, Python, Docker Compose, and Git.

## Goals

- Define a canonical model for issuers, instruments, exchanges, currencies, and listings.
- Preserve stable internal identities independently of provider identifiers.
- Preserve assigned canonical UUIDs in a persistent identity registry across dbt runs and full rebuilds.
- Support instruments listed on multiple exchanges.
- Resolve provider identifiers with explicit matched, unresolved, and ambiguous outcomes.
- Apply attribute-level source-priority rules and retain the selected source provenance.
- Make data-quality failures visible, reproducible, and explainable.
- Demonstrate reproducible, explainable engineering patterns with a local development environment.

## Scope

The initial domain covers reference and master data for financial instruments and their exchange listings. The MVP uses synthetic providers with explicitly instrument-level identifiers, focuses primarily on equities and bonds, and supports fiat currencies only. The canonical layer is current-state oriented, with a separate Phase 9 periodic snapshot for observed instrument-golden history. Crosswalk and lineage tables describe the current mastered state; `dq_issues` retains the lifecycle of detected issues. Full source snapshots, raw ingestion tables, source-effective-time reconstruction, security-price data, corporate actions, orders/trades, listing crosswalks, and advanced fuzzy matching are out of scope for the MVP.

ISIN is the primary matching signal when present and valid, but it is optional. Instruments without an ISIN must remain representable, and a failed or ambiguous match must not be forced into a canonical instrument.

## Development phases

1. **Phase 1 — Data model design:** document the domain model, architecture, constraints, assumptions, and decisions. Complete.
2. **Phase 2 — Repository and runtime bootstrap:** add Docker Compose, PostgreSQL, dbt Core/dbt-postgres, Python tooling, and Git conventions.
3. **Phase 3 — Synthetic source ingestion:** create repeatable synthetic provider data and load only the raw dbt seed layer. Complete.
4. **Phase 4 — Staging and normalization:** standardize source rows, map lightweight vocabularies, flag anomalies, deduplicate provider grain, and quarantine unusable rows. Complete.
5. **Phase 5 — Entity resolution and identity state:** assign/reuse persistent instrument UUIDs, preserve source mappings, produce explainable match decisions, queues, reconciliation outputs, and the instrument crosswalk. Complete.
6. **Phase 6 — Survivorship, lineage, and DQ:** implement attribute priorities, golden-record selection, provenance, and publication exceptions. Complete.
7. **Phase 7 — MVP quality gates and publication boundary:** enforce contracts, consolidate current DQ issues, gate consumer publication, and verify reconciliation. Complete.
8. **Phase 8 — Incremental golden-record demonstration:** add a parallel fingerprint-driven incremental table, controlled scenarios, equivalence checks, and recovery evidence. Complete.
9. **Phase 9 — Historical golden records:** add an isolated, check-strategy dbt snapshot of the authoritative golden record with SCD Type 2 tests and point-in-time querying. Complete.
10. **Phase 10 — Semantic layer:** add MetricFlow semantic models and centrally governed current-state metrics over the existing Gold relations. Complete.

Phases 1–10 are implemented: domain design, local environment, synthetic provider data, normalization, persistent identity and matching, survivorship and lineage, quality gates and publication boundary, incremental demonstration, periodic SCD Type 2 history, and MetricFlow semantics. Issuer/listing identity resolution, source-effective-time history, dashboards, and production orchestration remain planned or deferred.

## Local development environment

The repository uses Docker Compose to run PostgreSQL and a long-lived dbt development container. dbt connects to PostgreSQL through `profiles/profiles.yml`; all credentials are supplied through environment variables and are excluded from Git.

```bash
cp .env.example .env
# Edit .env and set a local POSTGRES_PASSWORD.
make up
make dbt-debug
make dbt-parse
make dbt-seed
make phase5
make query-smoke
```

Convenience commands are defined in `Makefile`:

- `make up` builds the dbt image and starts PostgreSQL and dbt.
- `make down` stops and removes containers but preserves the named PostgreSQL volume.
- `make logs` follows service logs.
- `make generate-data` regenerates the six deterministic Phase 3 CSV seeds.
- `make dbt-seed` loads the CSVs into PostgreSQL's `raw` schema.
- `make dbt-compile` compiles the Phase 4 graph without executing models.
- `make validate` starts from a fresh raw seed load, runs the dependency-ordered pipeline through incremental processing and SCD Type 2 snapshots, validates MetricFlow configuration, and queries the PostgreSQL smoke-test relation. It expects the local Compose services to be available and uses the persistent local volume; it does not delete database data. For an isolated clean-database run, use a separate Compose project name and volume.

The Compose file declares the persistent `financial_mdm_postgres_data` volume. Do not use `docker compose down -v` unless local database data is intentionally being deleted.

## Version choices

- PostgreSQL `16.4-alpine` is pinned for a small, reproducible local database image.
- Python `3.11.14-slim-bookworm` matches the available local Python 3.11 runtime and is supported by the selected dbt packages.
- `dbt-core==1.11.16` and `dbt-postgres==1.11.0` are pinned to the stable 1.11 compatibility line available for this environment. The adapter is explicitly installed alongside the matching dbt Core major/minor line rather than relying on a floating package install.
- `dbt-metricflow[dbt-postgres]==0.16.0` is pinned as the MetricFlow bundle. Its declared `dbt-core>=1.11,<1.13` range was verified against the existing dbt Core 1.11.16 and Python 3.11 environment; the installed bundle provides MetricFlow 0.214.0 and the `mf` CLI.
- Git is installed in the dbt image because `dbt debug` checks for it and future dbt package workflows depend on it.

## Phase 2 file roles

- `docker-compose.yml`: PostgreSQL and dbt services, health check, environment wiring, and persistent volume.
- `docker/dbt/Dockerfile`: pinned Python base image and dbt installation.
- `requirements.txt`: pinned `dbt-core` and `dbt-postgres` versions.
- `dbt_project.yml`: dbt project name, paths, and staging/intermediate/marts materialization defaults.
- `profiles/profiles.yml`: local PostgreSQL target using environment variables only.
- `.env.example`: non-secret local configuration template; `.env` is ignored.
- `models/marts/smoke_test.sql`: minimal dbt-to-PostgreSQL build check.
- `models/`, `seeds/`, `macros/`, `snapshots/`, `tests/`, and `analyses/`: prepared dbt project structure.

## Phase 10 semantic layer

Phase 10 adds `models/semantic_models.yml`, which describes the existing `marts.master_instrument`, `marts.instrument_crosswalk`, and `marts.current_data_quality_issues` relations to MetricFlow. It defines the current-state measures and metrics without duplicating golden-record or matching SQL. The installed dbt 1.11 semantic validator also requires a day-grain time spine, so `marts.metricflow_time_spine` is a small technical calendar; it is not a source observation timestamp and is not used by these current-state metric queries.

```bash
make metricflow-build
make metricflow-validate
make metricflow-query METRICS=total_instruments
docker compose run --rm dbt mf query \
  --metrics total_instruments \
  --group-by instrument__instrument_type
```

`mf validate-configs` validates both the semantic manifest and its PostgreSQL relations. `mf query` generates SQL from the semantic graph and runs that SQL in PostgreSQL. The Phase 10 results and reconciliation evidence are in [the semantic-layer documentation](docs/phase10_semantic_layer.md).

## Phase 3 synthetic raw data

The reproducible generator creates a 36-instrument synthetic universe—24 equities and 12 bonds—with overlapping but different provider coverage. It writes six CSV seeds: one instrument-observation seed and one listing-observation seed per provider. Provider instrument identifiers are instrument-level; listing identifiers and listing rows have a separate grain.

```bash
python3 scripts/generate_synthetic_providers.py --seed 20261218
```

Use the repository's actual dbt command for loading seeds:

```bash
docker compose run --rm dbt dbt seed --full-refresh
```

The seed tables are created in PostgreSQL schema `raw`. The CSVs and all raw columns are configured as text so malformed values, blanks, external IDs, timestamps, and leading zeros are preserved. See [Phase 3 raw data documentation](docs/phase3_raw_data.md) and the [expected-scenarios manifest](docs/phase3_expected_scenarios.yml).

## Phase 4 staging and normalization

```bash
make dbt-seed
docker compose run --rm dbt dbt parse
docker compose run --rm dbt dbt compile
docker compose run --rm dbt dbt build
```

The six source-specific staging models are views in the `analytics` schema. Intermediate instrument and listing models are also views. They preserve provider-level rows, normalize common fields, flag stale/missing/invalid/unmapped values, deterministically retain duplicate winners, and expose duplicate/quarantine/accounting views. No cross-provider entity resolution is performed. See [Phase 4 staging documentation](docs/phase4_staging.md).

## Phase 5 entity resolution and persistent identity state

Phase 5 deliberately separates durable identity state from rebuildable dbt transformations. The Python updater owns the PostgreSQL `identity` schema; dbt reads it through declared sources but never drops, recreates, or full-refreshes it.

Run the phases in this order:

```bash
make dbt-phase4
make identity-update
make dbt-phase5
```

Or run the complete sequence with `make phase5`. The identity updater creates/reuses UUIDs for accepted observations with valid normalized ISINs, stores confirmed source-to-instrument mappings, and leaves missing/invalid-ISIN observations for review. A valid unseen ISIN creates a registry identity only after the accepted normalized input has been produced and no contradictory evidence is found.

Phase 5 dbt models are views except for the rebuildable `marts.instrument_crosswalk` table. Candidate and decision models preserve provider grain; unresolved and ambiguous records remain in `analytics.int_instrument_matching_queue` with candidate IDs and reasons. Only `matched` decisions populate `matched_instrument_id`. Listing identity resolution is not implemented.

The persistent state can safely survive a dbt full-refresh:

```bash
docker compose run --rm dbt dbt build --full-refresh
make identity-update
make dbt-phase5
```

Do not use `docker compose down -v`: the named PostgreSQL volume contains the identity registry as well as local dbt data. See [Phase 5 entity-resolution documentation](docs/phase5_entity_resolution.md).

## Phase 6 survivorship and golden records

Run Phase 6 after Phase 4 and the persistent identity update. The convenience target rebuilds the rebuildable graph but never deletes the PostgreSQL volume or identity state:

```bash
make dbt-phase6
docker compose run --rm dbt dbt test --select tag:phase6
```

Phase 6 loads the source-system, fiat-currency, and attribute-priority configuration seeds, then builds candidate evaluation, ranking, conflict, winner, current `marts.master_instrument`, `marts.attribute_lineage`, and publication-exception models. Intermediate survivorship relations are views; consumer-facing golden, lineage, exception, source, currency, and priority relations are tables. Only `matched` instrument crosswalk decisions contribute candidates. Critical conflicts remain visible and withhold publication rather than producing fabricated values. See [Phase 6 survivorship documentation](docs/phase6_survivorship.md).

## Phase 7 quality gates and publication boundary

Run the final MVP sequence with:

```bash
make dbt-phase7
docker compose run --rm dbt dbt test --select tag:phase7
```

The sequence rebuilds staging through marts, reuses the persistent identity registry, then runs Phase 7 reconciliation tests. `marts.master_instrument` is the complete current golden-record dataset: it includes registered instruments withheld by a publication exception. `marts.published_instruments` is the smaller consumer-facing table and contains only rows whose current golden record has `publication_status = 'published'`. In the current synthetic data, the complete golden set has 35 rows, including 4 exceptions, while the approved publication set has 31 rows.

`marts.current_data_quality_issues` is a queryable current union of source quarantine, matching review, survivorship conflict, and publication-exception records. It is not an incident lifecycle ledger. Contracts enforce output column names and PostgreSQL types for `master_instrument`, `instrument_crosswalk`, and `published_instruments`; dbt tests enforce business invariants; database constraints protect durable identity state. These controls are complementary.

The dbt graph is rebuildable, but the multi-command sequence is not an atomic publication transaction. If a model or test fails, relations built earlier in the run may already have been replaced and later nodes may be skipped; an already-existing published table is not automatically rolled back. The identity updater runs as a separate transaction before matching/golden models and is not automatically rolled back by a later dbt failure. See [Phase 7 quality gates](docs/phase7_quality_gates.md).

## Phase 8 incremental golden-record demonstration

The validated full-rebuild `marts.master_instrument` remains authoritative. Phase 8 adds the parallel `marts.master_instrument_incremental` table, keyed by the persistent `instrument_id`, using dbt-postgres `delete+insert`. It compares a current fingerprint scan with the prior incremental table, upserts affected identities, and removes target rows no longer present in the current full golden set. The fingerprint includes source observations, matching decisions, survivorship rules, and freshness reference configuration.

```bash
make dbt-phase8
docker compose run --rm dbt python scripts/validate_incremental_golden.py
```

The scenario harness covers no-change replay, a provider attribute update, source-priority change without new provider data, source withdrawal, freshness expiration, and full-refresh recovery. It compares all business fields with the independently rebuilt `master_instrument` and checks that registry UUIDs remain stable. The current fingerprint scan is intentionally not presented as optimized CDC: the MVP still rebuilds upstream dbt views and scans the complete fingerprint state. Savings are therefore limited to affected-row upserts/deletes; larger theoretical benefits would require source change batches or durable watermarks. See [Phase 8 incremental documentation](docs/phase8_incremental.md).

## Phase 9 historical golden records

The authoritative `marts.master_instrument` table is snapshotted with dbt's SCD Type 2 check strategy:

```bash
make dbt-phase9
docker compose run --rm dbt python scripts/validate_snapshot_history.py
```

The snapshot is stored in `history.master_instrument_snapshot`, uses `instrument_id` as its stable business identity, tracks publication status and meaningful business attributes, and excludes volatile `created_at`/`updated_at` fields from change detection. `dbt_valid_from` and `dbt_valid_to` describe when dbt observed a version; they are not source-effective timestamps. See [Phase 9 historical documentation](docs/phase9_historical_golden_records.md).

## AI-assisted development token usage

The lightweight monitor in [docs/ai_token_usage.md](docs/ai_token_usage.md) tracks explicitly supplied token telemetry separately from MDM logic. It records input, cached-input, output, and total tokens when available, distinguishes measured from estimated values, deduplicates replayed event IDs, and applies configurable warnings from [config/token_budget.json](config/token_budget.json).

No reliable historical token counts were available from the inspected local Codex metadata, so historical usage is reported as unavailable. The monitor does not infer tokens from prompts, conversation text, bytes, or subscription billing. Run its tests with `python3 -m unittest tests/test_token_usage.py`.

## Phase 1 deliverables

- [Domain model](docs/domain_model.md)
- [Architecture overview](docs/architecture.md)
- [ADR 001: Canonical data model](docs/decisions/001-canonical-data-model.md)
