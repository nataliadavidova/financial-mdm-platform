import json
import tempfile
import unittest
from pathlib import Path

from scripts.token_usage import (
    aggregate_events,
    build_report,
    ingest,
    normalize_event,
    threshold_status,
)


class TokenUsageTests(unittest.TestCase):
    def test_normalization_preserves_missing_fields(self):
        event = normalize_event(
            {
                "event_id": "e1",
                "phase": "phase_5",
                "measurement": "measured",
                "usage": {"input_tokens": 10, "output_tokens": 4},
            }
        )
        self.assertEqual(event["input_tokens"], 10)
        self.assertIsNone(event["cached_input_tokens"])
        self.assertIsNone(event["total_tokens"])

    def test_aggregation_separates_measured_and_estimated(self):
        result = aggregate_events(
            [
                normalize_event(
                    {"event_id": "e1", "phase": "phase_1", "measurement": "measured", "usage": {"total_tokens": 10}}
                ),
                normalize_event(
                    {"event_id": "e2", "phase": "phase_1", "measurement": "estimated", "usage": {"total_tokens": 7}}
                ),
            ]
        )
        phase = result["by_phase"]["phase_1"]
        self.assertEqual(phase["measured"]["total_tokens"]["sum_known"], 10)
        self.assertEqual(phase["estimated"]["total_tokens"]["sum_known"], 7)

    def test_duplicate_event_id_is_counted_once(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            input_path = directory / "events.jsonl"
            state_path = directory / "state.json"
            event = {"event_id": "same", "measurement": "measured", "usage": {"total_tokens": 11}}
            input_path.write_text(json.dumps(event) + "\n" + json.dumps(event) + "\n", encoding="utf-8")
            result = ingest(input_path, state_path)
            self.assertEqual(result["accepted_events"], 1)
            self.assertEqual(result["duplicate_events"], 1)
            self.assertEqual(len(json.loads(state_path.read_text(encoding="utf-8"))["events"]), 1)

    def test_missing_telemetry_is_not_zero(self):
        result = aggregate_events([normalize_event({"event_id": "empty", "phase": "phase_2"})])
        total = result["cumulative"]["unknown"]["total_tokens"]
        self.assertEqual(total["known_events"], 0)
        self.assertEqual(total["missing_events"], 1)
        self.assertEqual(result["cumulative"]["events_without_telemetry"], 1)

    def test_threshold_states(self):
        observed = {"sum_known": 10, "known_events": 1, "missing_events": 0}
        self.assertEqual(threshold_status(observed, 10)["status"], "warning")
        self.assertEqual(threshold_status(observed, 11)["status"], "ok")
        self.assertEqual(
            threshold_status({"sum_known": 10, "known_events": 1, "missing_events": 1}, 11)["status"],
            "incomplete",
        )
        self.assertEqual(
            threshold_status({"sum_known": 0, "known_events": 0, "missing_events": 1}, 11)["status"],
            "unavailable",
        )

    def test_report_contains_no_raw_event_content(self):
        state = {
            "tracking_started_at": "2026-12-18T00:00:00+00:00",
            "events": [normalize_event({"event_id": "e1", "phase": "phase_5", "measurement": "measured", "usage": {"total_tokens": 3}})],
        }
        report = build_report(state, {"warnings": {"cumulative_measured_total_tokens": 100}})
        rendered = json.dumps(report)
        self.assertNotIn("prompt", rendered.lower())
        self.assertNotIn("conversation", rendered.lower())


if __name__ == "__main__":
    unittest.main()
