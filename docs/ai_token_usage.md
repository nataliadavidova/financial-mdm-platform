# AI-assisted development token usage

## Purpose

This component tracks token telemetry for the development project without mixing monitoring concerns into the financial-instrument MDM models. It makes no LLM calls and does not store prompts, conversation text, credentials, or raw provider payloads.

## Telemetry inspection result

The local Codex metadata sources were inspected read-only:

- Codex turn metadata SQLite contained turn/fact records but no documented input, cached-input, output, or total-token columns.
- Codex local catalog and active-turn metadata contained thread and environment metadata, but no token counts.
- Codex logs contained estimated byte counts, not token counts.
- Environment metadata exposed session/thread identifiers, not token usage.

Therefore exact historical usage before this component begins is **unavailable**. No historical token counts are inferred from bytes, prompt length, conversation files, or model names. Tracking begins when sanitized telemetry events are first ingested.

## Event contract

The script accepts JSONL events. Only these fields are retained:

```json
{
  "event_id": "provider-event-001",
  "timestamp": "2026-12-18T12:00:00Z",
  "source": "codex_usage_export",
  "phase": "phase_5",
  "task_id": "entity_resolution",
  "measurement": "measured",
  "usage": {
    "input_tokens": 1200,
    "cached_input_tokens": 400,
    "output_tokens": 300,
    "total_tokens": 1500
  }
}
```

`measurement` must be `measured`, `estimated`, or `unknown`. Counts are accepted only as explicit non-negative integers. Missing fields remain missing; totals are not calculated from partial fields because cached-input semantics vary by provider.

Phase and task attribution is used only when supplied by a reliable event source. Otherwise the event is reported as `unattributed`.

## Commands

```bash
python3 scripts/token_usage.py ingest \
  --input /path/to/sanitized_usage_events.jsonl

python3 scripts/token_usage.py report \
  --config config/token_budget.json

python3 scripts/token_usage.py report \
  --config config/token_budget.json \
  --format json
```

The cumulative state is written to `monitoring/token_usage_state.json`, which is ignored by Git. Events with the same non-empty `event_id` are counted once across replays. Events without an ID are retained and flagged as unkeyed because they cannot be safely deduplicated.

## Budget warnings and interpretation

`config/token_budget.json` contains configurable measured-total-token thresholds for the cumulative project and each phase. Warning states are:

- `warning`: known measured total is at or above the configured threshold.
- `ok`: all relevant totals are known and below the threshold.
- `incomplete`: some relevant totals are missing, so the observed total is not complete.
- `unavailable`: no measured total is available.
- `not_configured`: no threshold exists.

Estimated and unknown usage is reported separately and is not represented as measured billing. No subscription charge is calculated because billing evidence is unavailable.
