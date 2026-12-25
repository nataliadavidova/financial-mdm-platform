#!/usr/bin/env python3
"""Track token-usage telemetry without retaining prompts or conversation data.

The script consumes a small JSONL event contract. It does not call an LLM or
try to infer token counts from text. Missing token fields remain unavailable.
State contains only normalized event metadata, token counts, and aggregates
needed for idempotent replay and reporting.
"""

from __future__ import annotations

import argparse
import json
import os
import tempfile
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


TOKEN_FIELDS = (
    "input_tokens",
    "cached_input_tokens",
    "output_tokens",
    "total_tokens",
)
MEASUREMENTS = ("measured", "estimated", "unknown")
DEFAULT_STATE = Path("monitoring/token_usage_state.json")
DEFAULT_CONFIG = Path("config/token_budget.json")


class UsageEventError(ValueError):
    """Raised when an event cannot be normalized safely."""


def utc_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()


def _optional_nonnegative_int(value: Any, field: str) -> int | None:
    if value is None or value == "":
        return None
    if isinstance(value, bool) or not isinstance(value, int) or value < 0:
        raise UsageEventError(f"{field} must be a non-negative integer or null")
    return value


def _optional_text(value: Any) -> str | None:
    if value is None:
        return None
    if not isinstance(value, str):
        raise UsageEventError("text metadata must be a string or null")
    value = value.strip()
    return value or None


def _first_present(objects: list[dict[str, Any]], aliases: tuple[str, ...]) -> Any:
    for obj in objects:
        for alias in aliases:
            if alias in obj:
                return obj[alias]
    return None


def normalize_event(raw: dict[str, Any]) -> dict[str, Any]:
    """Whitelist a telemetry event and preserve missing values as null."""
    if not isinstance(raw, dict):
        raise UsageEventError("event must be a JSON object")

    usage = raw.get("usage")
    if usage is None:
        usage = raw
    if not isinstance(usage, dict):
        raise UsageEventError("usage must be a JSON object")

    objects = [usage, raw]
    aliases = {
        "input_tokens": ("input_tokens", "prompt_tokens"),
        "cached_input_tokens": (
            "cached_input_tokens",
            "input_cached_tokens",
            "cache_read_input_tokens",
        ),
        "output_tokens": ("output_tokens", "completion_tokens"),
        "total_tokens": ("total_tokens",),
    }
    normalized = {
        field: _optional_nonnegative_int(
            _first_present(objects, names), field
        )
        for field, names in aliases.items()
    }

    measurement = _optional_text(raw.get("measurement")) or "unknown"
    if measurement not in MEASUREMENTS:
        raise UsageEventError("measurement must be measured, estimated, or unknown")

    return {
        "event_id": _optional_text(raw.get("event_id", raw.get("id"))),
        "timestamp": _optional_text(raw.get("timestamp")),
        "source": _optional_text(raw.get("source")) or "unspecified",
        "phase": _optional_text(raw.get("phase")) or "unattributed",
        "task_id": _optional_text(raw.get("task_id")),
        "measurement": measurement,
        **normalized,
    }


def empty_state() -> dict[str, Any]:
    return {
        "schema_version": 1,
        "tracking_started_at": None,
        "last_ingested_at": None,
        "events": [],
    }


def load_json(path: Path, default: dict[str, Any]) -> dict[str, Any]:
    if not path.exists():
        return default
    with path.open(encoding="utf-8") as handle:
        value = json.load(handle)
    if not isinstance(value, dict):
        raise ValueError(f"{path} must contain a JSON object")
    return value


def save_json(path: Path, value: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(value, handle, indent=2, sort_keys=True)
            handle.write("\n")
        os.replace(temporary_name, path)
    finally:
        if os.path.exists(temporary_name):
            os.unlink(temporary_name)


def ingest(input_path: Path, state_path: Path) -> dict[str, int]:
    state = load_json(state_path, empty_state())
    state.setdefault("events", [])
    seen_ids = {
        event.get("event_id") for event in state["events"] if event.get("event_id")
    }
    accepted = duplicates = invalid = unkeyed = 0

    with input_path.open(encoding="utf-8") as handle:
        for line_number, line in enumerate(handle, start=1):
            if not line.strip():
                continue
            try:
                raw = json.loads(line)
                event = normalize_event(raw)
                event_id = event.get("event_id")
                if event_id and event_id in seen_ids:
                    duplicates += 1
                    continue
                if event_id:
                    seen_ids.add(event_id)
                else:
                    unkeyed += 1
                state["events"].append(event)
                accepted += 1
            except (json.JSONDecodeError, UsageEventError, TypeError) as exc:
                invalid += 1
                print(f"ignored line {line_number}: {exc}")

    now = utc_now()
    state["tracking_started_at"] = state.get("tracking_started_at") or now
    state["last_ingested_at"] = now
    save_json(state_path, state)
    return {
        "accepted_events": accepted,
        "duplicate_events": duplicates,
        "invalid_events": invalid,
        "unkeyed_events": unkeyed,
        "cumulative_events": len(state["events"]),
    }


def _empty_usage() -> dict[str, Any]:
    return {
        field: {"sum_known": None, "known_events": 0, "missing_events": 0}
        for field in TOKEN_FIELDS
    }


def _empty_bucket() -> dict[str, Any]:
    return {
        "events": 0,
        "events_with_any_usage": 0,
        "events_without_telemetry": 0,
        "measured": _empty_usage(),
        "estimated": _empty_usage(),
        "unknown": _empty_usage(),
    }


def _add_event(bucket: dict[str, Any], event: dict[str, Any]) -> None:
    bucket["events"] += 1
    if any(event.get(field) is not None for field in TOKEN_FIELDS):
        bucket["events_with_any_usage"] += 1
    else:
        bucket["events_without_telemetry"] += 1

    measurement = event.get("measurement", "unknown")
    if measurement not in MEASUREMENTS:
        measurement = "unknown"
    usage = bucket[measurement]
    for field in TOKEN_FIELDS:
        value = event.get(field)
        if value is None:
            usage[field]["missing_events"] += 1
        else:
            usage[field]["sum_known"] = (usage[field]["sum_known"] or 0) + value
            usage[field]["known_events"] += 1


def aggregate_events(events: list[dict[str, Any]]) -> dict[str, Any]:
    cumulative = _empty_bucket()
    phases: dict[str, dict[str, Any]] = defaultdict(_empty_bucket)
    tasks: dict[str, dict[str, Any]] = defaultdict(_empty_bucket)
    for event in events:
        _add_event(cumulative, event)
        _add_event(phases[event.get("phase") or "unattributed"], event)
        task_key = event.get("task_id") or "unattributed"
        _add_event(tasks[task_key], event)
    return {
        "cumulative": cumulative,
        "by_phase": dict(sorted(phases.items())),
        "by_task": dict(sorted(tasks.items())),
    }


def threshold_status(observed: dict[str, Any], threshold: int | None) -> dict[str, Any]:
    if threshold is None:
        return {"status": "not_configured"}
    if not isinstance(threshold, int) or threshold < 0:
        raise ValueError("thresholds must be non-negative integers")
    total = observed["sum_known"] if observed["known_events"] else None
    missing = observed["missing_events"]
    if observed["known_events"] == 0:
        status = "unavailable"
    elif total >= threshold:
        status = "warning"
    elif missing:
        status = "incomplete"
    else:
        status = "ok"
    return {
        "status": status,
        "threshold": threshold,
        "observed_known": total,
        "missing_events": missing,
    }


def build_report(state: dict[str, Any], config: dict[str, Any]) -> dict[str, Any]:
    events = state.get("events", [])
    aggregates = aggregate_events(events)
    warnings = config.get("warnings", {})
    cumulative_threshold = warnings.get("cumulative_measured_total_tokens")
    phase_default = warnings.get("default_phase_measured_total_tokens")
    phase_thresholds = warnings.get("phase_measured_total_tokens", {})
    phase_warnings = {}
    for phase, bucket in aggregates["by_phase"].items():
        threshold = phase_thresholds.get(phase, phase_default)
        phase_warnings[phase] = threshold_status(
            bucket["measured"]["total_tokens"], threshold
        )

    return {
        "tracking": {
            "tracking_started_at": state.get("tracking_started_at"),
            "exact_historical_usage_before_tracking": "unavailable",
            "billing_status": "not_available_from_local_telemetry",
        },
        "cumulative": aggregates["cumulative"],
        "by_phase": aggregates["by_phase"],
        "by_task": aggregates["by_task"],
        "warnings": {
            "cumulative_measured_total_tokens": threshold_status(
                aggregates["cumulative"]["measured"]["total_tokens"],
                cumulative_threshold,
            ),
            "by_phase": phase_warnings,
        },
    }


def _format_metric(bucket: dict[str, Any], measurement: str, field: str) -> str:
    metric = bucket[measurement][field]
    value = metric["sum_known"] if metric["known_events"] else "unavailable"
    return f"{value} ({metric['known_events']} known; {metric['missing_events']} missing)"


def markdown_report(report: dict[str, Any]) -> str:
    tracking = report["tracking"]
    cumulative = report["cumulative"]
    lines = [
        "# AI Development Token Usage",
        "",
        f"Tracking started: {tracking['tracking_started_at'] or 'not started'}",
        "Historical exact usage before tracking: unavailable.",
        "Token usage is not subscription billing; local billing evidence is unavailable.",
        "",
        "## Cumulative usage",
        "",
        "| Measurement | Input | Cached input | Output | Total |",
        "|---|---:|---:|---:|---:|",
    ]
    for measurement in ("measured", "estimated", "unknown"):
        lines.append(
            f"| {measurement} | {_format_metric(cumulative, measurement, 'input_tokens')} "
            f"| {_format_metric(cumulative, measurement, 'cached_input_tokens')} "
            f"| {_format_metric(cumulative, measurement, 'output_tokens')} "
            f"| {_format_metric(cumulative, measurement, 'total_tokens')} |"
        )

    lines.extend(["", "## Usage by phase", "", "| Phase | Events | Measured total | Estimated total |", "|---|---:|---:|---:|"])
    for phase, bucket in report["by_phase"].items():
        lines.append(
            f"| {phase} | {bucket['events']} | "
            f"{_format_metric(bucket, 'measured', 'total_tokens')} | "
            f"{_format_metric(bucket, 'estimated', 'total_tokens')} |"
        )

    lines.extend(["", "## Warnings", ""])
    cumulative_warning = report["warnings"]["cumulative_measured_total_tokens"]
    lines.append(f"- Cumulative measured total: `{cumulative_warning['status']}`.")
    for phase, warning in report["warnings"]["by_phase"].items():
        lines.append(f"- `{phase}` measured total: `{warning['status']}`.")
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)

    ingest_parser = subparsers.add_parser("ingest", help="ingest sanitized JSONL telemetry")
    ingest_parser.add_argument("--input", type=Path, required=True)
    ingest_parser.add_argument("--state", type=Path, default=DEFAULT_STATE)

    report_parser = subparsers.add_parser("report", help="render cumulative usage")
    report_parser.add_argument("--state", type=Path, default=DEFAULT_STATE)
    report_parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    report_parser.add_argument("--format", choices=("markdown", "json"), default="markdown")

    args = parser.parse_args()
    if args.command == "ingest":
        print(json.dumps(ingest(args.input, args.state), sort_keys=True))
        return 0

    state = load_json(args.state, empty_state())
    config = load_json(args.config, {"warnings": {}})
    report = build_report(state, config)
    if args.format == "json":
        print(json.dumps(report, indent=2, sort_keys=True))
    else:
        print(markdown_report(report), end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
