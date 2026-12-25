# Phase 9 — Historical Golden Records

Phase 9 adds a dbt snapshot of the authoritative current golden record. It does not modify current-state models, the persistent identity registry, the incremental demonstration, or consumer publication logic.

## Snapshot contract

`history.master_instrument_snapshot` has one row per observed SCD Type 2 version of a canonical instrument. `instrument_id` is the stable business identity and `dbt_scd_id` is the unique historical version identifier.

The snapshot uses dbt's `check` strategy and tracks these business attributes:

- `issuer_id`
- `isin`
- `instrument_name`
- `instrument_type`
- `issue_currency_id`
- `maturity_date`
- `instrument_status`
- `publication_status`
- `publication_exception_reason`

The current model's `created_at` and `updated_at` are excluded because they are operational/reference timestamps rather than business change signals. Publication status is included so a published-to-exception or exception-to-published transition creates a historical version.

## Observation time versus source effective time

`dbt_valid_from` records when dbt observed a version during snapshot execution. `dbt_valid_to` records when a later execution observed a changed or deleted version. They do not represent when a provider's source change became economically or legally effective. The snapshot does not currently carry source-level effective dates, and `master_instrument.updated_at` is not used as a substitute.

Because snapshots are periodic, a source value that changes and changes back between runs may never appear in history. Late-arriving records, snapshot frequency, scheduler delays, clock differences, and hard-delete handling can all affect the observed intervals. This is not a complete event-time audit trail.

## Execution

```bash
make dbt-phase9
```

The command rebuilds the current platform, runs the snapshot against `marts.master_instrument`, and executes the Phase 9 tests. Repeating only the snapshot command with no current-state change is idempotent and should insert zero rows.

## Validation harness

```bash
docker compose run --rm dbt python scripts/validate_snapshot_history.py
```

The harness uses temporary schemas named `history_phase9_validation_*`. It does not drop the real `history` schema or the PostgreSQL volume. Each scenario creates an initial 35-row history, repeats the snapshot without changes, applies one controlled current-state mutation, rebuilds the current golden models, snapshots again, checks the SCD2 invariants and UUID stability, restores the mutation, and drops only its temporary schema.

Observed validation results:

| Scenario | Initial versions | Replay versions | Final versions | Result |
|---|---:|---:|---:|---|
| Provider attribute change | 35 | 35 | 36 | Passed |
| Survivorship priority change | 35 | 35 | 37 | Passed |
| Publication status change | 35 | 35 | 36 | Passed |
| No-change replay | 35 | 35 | 35 | Passed |

The real `history.master_instrument_snapshot` was initialized with 35 rows and a repeated snapshot returned `INSERT 0 0`. All three Phase 9 dbt tests passed.

## Point-in-time query

```sql
select instrument_id, isin, instrument_name, publication_status,
       dbt_valid_from, dbt_valid_to
from history.master_instrument_snapshot
where instrument_id = :instrument_id
  and dbt_valid_from <= :as_of_observation_time
  and (dbt_valid_to > :as_of_observation_time or dbt_valid_to is null);
```

The interval is treated as half-open: `[dbt_valid_from, dbt_valid_to)`, with a NULL end representing the current observed version.

## Limitations

- This is periodic snapshot history, not source-effective-time or event-sourced history.
- Only the authoritative instrument golden record is historized; issuer and listing history remain deferred.
- Snapshot execution is separate from dbt model publication and is not one transaction with current-state rebuilding.
- Hard-delete behavior closes observed rows but does not itself retire persistent identities.
- No orchestration, backfill workflow, audit-event store, or historical lineage versioning is introduced.
