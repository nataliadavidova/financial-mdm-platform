# Phase 10 — Semantic Layer with MetricFlow

Phase 10 adds a small semantic layer over the already validated current-state Gold relations. It centralizes metric definitions and lets MetricFlow generate SQL for PostgreSQL. It does not replace dbt transformation models and it does not change identity, crosswalk, survivorship, publication, or snapshot logic.

## Compatibility decision

The project remains on the existing dbt 1.11 line:

```text
Python          3.11.14-slim-bookworm
dbt-core        1.11.16
dbt-postgres    1.11.0
dbt-metricflow  0.16.0
MetricFlow      0.214.0  (installed by the bundle)
```

`dbt-metricflow==0.16.0` declares `dbt-core>=1.11,<1.13` and Python `>=3.10,<3.15`. The package metadata was checked before installation, and the image build installed the exact requested versions without upgrading dbt to a new major line. The official local CLI is `mf`; its supported commands include `validate-configs` and `query`.

References: [dbt MetricFlow commands](https://docs.getdbt.com/docs/build/metricflow-commands), [dbt semantic models](https://docs.getdbt.com/docs/build/semantic-models), and [`dbt-metricflow` package metadata](https://pypi.org/project/dbt-metricflow/).

## What the semantic layer means

- A dbt SQL model builds a relation. For example, `marts.master_instrument` contains the current mastered instrument rows.
- A semantic model describes that relation to MetricFlow: its grain, entities, dimensions, and measures.
- An entity is a key that identifies a row or provides a valid join path. `instrument_id` is the primary entity of the instrument semantic model.
- A categorical dimension is a grouping/filtering attribute, such as `instrument_type` or `publication_status`.
- A measure is an aggregation at the relation grain, such as counting non-null `instrument_id` values.
- A metric is a governed business calculation built from measures. A simple metric exposes one aggregation; a ratio combines two metrics and uses a zero-safe denominator.

MetricFlow reads this metadata, plans the required source scans, dimensions, filters, aggregations, and joins, then renders SQL for the configured adapter. PostgreSQL executes the generated SQL and returns the result. This means an analyst can request the same centrally defined metric with different dimensions without copying the business rule into every query.

## Model grains and available dimensions

| Semantic model | Relation | Grain | Entities | Dimensions used in this MVP |
|---|---|---|---|---|
| `master_instrument` | `marts.master_instrument` | one current golden row per registered `instrument_id` | primary `instrument`; `instrument_id` | `instrument_type`, `publication_status`, `instrument_status` |
| `instrument_crosswalk` | `marts.instrument_crosswalk` | one current accepted provider observation per crosswalk ID | primary `source_mapping`; nullable foreign `instrument` | `source_system_code`, `match_status`, `match_method` |
| `current_data_quality_issues` | `marts.current_data_quality_issues` | one current DQ issue row per `dq_issue_id` | primary `dq_issue`; nullable foreign `instrument` | `issue_type`, `severity`, `rule_code`, `source_system_code` |

The model also declares `updated_at` as a day-grain technical time dimension because the installed dbt 1.11 semantic validator requires measures to have an aggregation time dimension and a day-grain time spine. In the actual Gold SQL, `master_instrument.updated_at` and `created_at` are copied from the configured normalization reference timestamp; crosswalk `updated_at` uses the same as-of value; DQ `updated_at` is nullable for issue types that have no update timestamp. These are not provider source-effective times, so no Phase 10 metric groups by them and no current-state count is summed across observation dates.

The technical `marts.metricflow_time_spine` contains 5,844 calendar dates from 2020-01-01 through 2035-12-31. It is a validator dependency, not a business fact or fabricated provider observation.

## Actual YAML examples

The following is taken from `models/semantic_models.yml`:

```yaml
semantic_models:
  - name: master_instrument
    model: ref('master_instrument')
    defaults:
      agg_time_dimension: updated_at
    entities:
      - name: instrument
        type: primary
        expr: instrument_id
    dimensions:
      - name: instrument_type
        type: categorical
        expr: instrument_type
      - name: publication_status
        type: categorical
        expr: publication_status
    measures:
      - name: instrument_count
        agg: count
        expr: instrument_id

metrics:
  - name: publication_rate
    type: ratio
    type_params:
      numerator: published_instruments_count
      denominator: total_instruments
```

The publication filter uses the semantic entity-qualified dimension name actually exposed by MetricFlow:

```yaml
filter: "{{ Dimension('instrument__publication_status') }} = 'published'"
```

The corresponding source-mapping filter is `source_mapping__match_status`. This qualification matters: the semantic entity name is the valid MetricFlow path, not the physical dbt model name.

## Governed metrics

The eight implemented metrics are:

| Metric | Definition |
|---|---|
| `total_instruments` | all rows in the complete current golden dataset |
| `published_instruments_count` | current golden rows where `publication_status = 'published'` |
| `publication_exceptions_count` | current golden rows where `publication_status = 'publication_exception'` |
| `publication_rate` | published / total, on a 0–1 scale |
| `total_source_mappings` | all current crosswalk rows |
| `matched_source_mappings` | crosswalk rows where `match_status = 'matched'` |
| `matching_rate` | matched / total source mappings, on a 0–1 scale |
| `current_dq_issues_count` | all current DQ issue rows |

MetricFlow generated ratio SQL with `NULLIF(denominator, 0)`, so a zero denominator becomes `NULL` instead of a PostgreSQL division-by-zero error. A controlled no-provider query generated that expression successfully; the MVP does not alter business data just to manufacture a zero-denominator row.

## Architecture

```mermaid
flowchart LR
    G[marts.master_instrument] --> S1[Semantic model<br/>master_instrument]
    X[marts.instrument_crosswalk] --> S2[Semantic model<br/>instrument_crosswalk]
    Q[marts.current_data_quality_issues] --> S3[Semantic model<br/>current_data_quality_issues]
    T[marts.metricflow_time_spine] -. required technical calendar .-> S1
    S1 --> M[Governed metrics]
    S2 --> M
    S3 --> M
    M --> MF[MetricFlow query planner]
    MF --> SQL[Generated PostgreSQL SQL]
    SQL --> PG[(PostgreSQL)]
```

The crosswalk-to-instrument relationship is declared as a nullable foreign entity, but the current crosswalk grain is one-to-many relative to instruments and unresolved rows do not have a canonical ID. The demonstration therefore avoids a cross-model metric query that could fan out or silently remove unresolved mappings. The multi-metric demonstration uses compatible metrics from the same instrument semantic model.

## Reproduce

The image is rebuilt only when dependencies change. The commands below preserve the existing PostgreSQL volume:

```bash
docker compose build dbt
docker compose run --rm dbt dbt parse
docker compose run --rm dbt dbt compile
docker compose run --rm dbt dbt build --select metricflow_time_spine
docker compose run --rm dbt mf validate-configs --show-all
```

Representative queries actually executed:

```bash
docker compose run --rm dbt mf query \
  --metrics total_instruments --explain

docker compose run --rm dbt mf query \
  --metrics total_instruments \
  --group-by instrument__instrument_type \
  --order instrument__instrument_type --explain

docker compose run --rm dbt mf query \
  --metrics matching_rate \
  --group-by source_mapping__source_system_code \
  --order source_mapping__source_system_code --explain

docker compose run --rm dbt mf query \
  --metrics current_dq_issues_count \
  --group-by dq_issue__issue_type \
  --order dq_issue__issue_type

docker compose run --rm dbt mf query \
  --metrics total_instruments \
  --where "{{ Dimension('instrument__publication_status') }} = 'published'"

docker compose run --rm dbt mf query \
  --metrics total_instruments,published_instruments_count,publication_rate
```

## Actual generated SQL

`mf query --metrics total_instruments --explain` generated:

```sql
SELECT
  SUM(CASE WHEN instrument_id IS NOT NULL THEN 1 ELSE 0 END) AS total_instruments
FROM "financial_mdm"."marts"."master_instrument" master_instrument_src_10000
```

The instrument-type query generated a source scan and an aggregation at the requested dimension:

```sql
SELECT
  instrument__instrument_type,
  SUM(__total_instruments) AS total_instruments
FROM (
  SELECT
    instrument_type AS instrument__instrument_type,
    CASE WHEN instrument_id IS NOT NULL THEN 1 ELSE 0 END AS __total_instruments
  FROM "financial_mdm"."marts"."master_instrument" master_instrument_src_10000
) subq_3
GROUP BY instrument__instrument_type
ORDER BY instrument__instrument_type
```

The matching-rate query generated separate numerator and denominator aggregates, then combined them by the source-system dimension. The generated ratio includes a zero-safe denominator:

```sql
WITH sma_10002_cte AS (
  SELECT
    source_system_code AS source_mapping__source_system_code,
    match_status AS source_mapping__match_status,
    CASE WHEN instrument_crosswalk_id IS NOT NULL THEN 1 ELSE 0 END AS __total_source_mappings,
    CASE WHEN instrument_crosswalk_id IS NOT NULL THEN 1 ELSE 0 END AS __matched_source_mappings
  FROM "financial_mdm"."marts"."instrument_crosswalk" instrument_crosswalk_src_10000
)
SELECT
  source_mapping__source_system_code,
  CAST(matched_source_mappings AS DOUBLE PRECISION)
    / CAST(NULLIF(total_source_mappings, 0) AS DOUBLE PRECISION) AS matching_rate
FROM (
  SELECT
    COALESCE(subq_6.source_mapping__source_system_code,
             subq_11.source_mapping__source_system_code) AS source_mapping__source_system_code,
    MAX(subq_6.matched_source_mappings) AS matched_source_mappings,
    MAX(subq_11.total_source_mappings) AS total_source_mappings
  FROM (
    SELECT source_mapping__source_system_code,
           SUM(matched_source_mappings) AS matched_source_mappings
    FROM (
      SELECT source_mapping__source_system_code,
             source_mapping__match_status,
             __matched_source_mappings AS matched_source_mappings
      FROM sma_10002_cte
    ) subq_2
    WHERE source_mapping__match_status = 'matched'
    GROUP BY source_mapping__source_system_code
  ) subq_6
  FULL OUTER JOIN (
    SELECT source_mapping__source_system_code,
           SUM(__total_source_mappings) AS total_source_mappings
    FROM sma_10002_cte
    GROUP BY source_mapping__source_system_code
  ) subq_11
    ON subq_6.source_mapping__source_system_code = subq_11.source_mapping__source_system_code
  GROUP BY COALESCE(subq_6.source_mapping__source_system_code,
                    subq_11.source_mapping__source_system_code)
) subq_12
ORDER BY source_mapping__source_system_code
```

This is the actual generated SQL captured from the command above. The multi-metric query also generated a single source scan, separate compatible aggregates, and a ratio calculation for the instrument semantic model.

## Results and independent reconciliation

MetricFlow returned the following results from the existing PostgreSQL data:

| Query | MetricFlow result |
|---|---:|
| total instruments | 35 |
| published instruments | 31 |
| publication exceptions | 4 |
| publication rate | 0.885714 |
| total source mappings | 94 |
| matched source mappings | 89 |
| overall matching rate | 0.946809 |
| current DQ issues | 22 |

Grouped results:

| Instrument type | Instruments |
|---|---:|
| bond | 11 |
| equity | 24 |

| Source system | Total mappings | Matched | Matching rate |
|---|---:|---:|---:|
| PROVIDER_A | 30 | 28 | 0.933333 |
| PROVIDER_B | 34 | 32 | 0.941176 |
| PROVIDER_C | 30 | 29 | 0.966667 |

| DQ issue type | Current issues |
|---|---:|
| instrument_quarantine | 5 |
| listing_quarantine | 1 |
| matching_queue | 5 |
| publication_exception | 4 |
| survivorship_conflict | 7 |

Independent direct PostgreSQL reconciliation produced the same totals and grouped values. The persistent identity registry had 35 rows and 35 distinct UUIDs. The historical snapshot had 35 rows, 35 distinct instruments, 35 current versions, and 35 distinct SCD version IDs. MetricFlow queries did not write to either relation.

## Validation actually executed

- `docker compose build dbt`: passed; installed dbt Core 1.11.16, dbt-postgres 1.11.0, dbt-metricflow 0.16.0, and MetricFlow 0.214.0.
- `dbt parse`: passed; 3 semantic models and 8 metrics discovered.
- `dbt compile`: passed.
- `mf validate-configs --show-all`: passed with zero errors, future errors, or warnings, including data-warehouse checks.
- `dbt build --select metricflow_time_spine`: passed; 5,844 calendar rows and two schema tests passed.
- Real MetricFlow queries: passed for no dimensions, instrument type, source system matching rate, DQ issue type, a publication-status filter, multiple compatible metrics, and a controlled no-provider zero-denominator query.
- Existing regression tests excluding the unavailable Phase 8 intermediate relation: 160/160 passed.
- Existing Phase 9 snapshot tests: 8/8 passed.

An unfiltered `dbt test` was also executed: 171/174 passed and three tests errored because the pre-existing `marts.int_incremental_instrument_change_fingerprints` relation is not present in the current database. Those three failures are unrelated to Phase 10 semantic metadata; the Phase 8 incremental model is outside this phase and was not rebuilt or changed.

## Limitations and exclusions

- MetricFlow does not provide a safe cross-model join demonstration here because crosswalk and DQ relations can be one-to-many or contain null canonical IDs. The MVP avoids fan-out rather than presenting a misleading combined number.
- The current metrics are not time-series metrics. `updated_at` is an as-of/reference timestamp, not provider effective time; no time grouping is exposed as a business claim.
- The technical calendar is limited to 2020–2035 and is only a validator dependency.
- There is no BI tool, dashboard, API, orchestration, incremental semantic cache, or paid dbt service.
- Current DQ issues are a current projection, not incident lifecycle history.
- MetricFlow dependency compatibility was verified for the current environment; future dbt upgrades should re-check the bundled package rather than independently upgrading dbt.

No reliable Codex token telemetry was available from supported local metadata, so Phase 10 token usage is unavailable. No prompts, conversation content, credentials, or inferred billing amounts were added to project reports.
