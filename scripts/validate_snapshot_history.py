#!/usr/bin/env python3
"""Validate Phase 9 snapshots in temporary history schemas.

The script never drops the real ``history`` schema. Each scenario gets a
fresh history_phase9_validation_* schema that is removed after the scenario.
Current-state raw/configuration mutations are restored before the next case.
"""

from __future__ import annotations

import json
import subprocess
from contextlib import closing

import psycopg2
from psycopg2 import sql
from psycopg2.extras import RealDictCursor

from validate_incremental_golden import (
    FULL_REBUILD,
    db_connection,
    scenario_priority_change,
    scenario_source_withdrawal,
    scenario_update_name,
    run_dbt,
)


SNAPSHOT_COLUMNS = (
    "dbt_scd_id",
    "instrument_id",
    "issuer_id",
    "isin",
    "instrument_name",
    "instrument_type",
    "issue_currency_id",
    "maturity_date",
    "instrument_status",
    "publication_status",
    "publication_exception_reason",
    "dbt_valid_from",
    "dbt_valid_to",
)
BUSINESS_COLUMNS = SNAPSHOT_COLUMNS[1:11]


def run_snapshot(schema: str) -> None:
    run_dbt(
        [
            "dbt",
            "snapshot",
            "--select",
            "master_instrument_snapshot",
            "--vars",
            json.dumps({"snapshot_target_schema": schema}),
        ]
    )


def drop_schema(conn, schema: str) -> None:
    with conn.cursor() as cursor:
        cursor.execute(
            sql.SQL("drop schema if exists {} cascade").format(sql.Identifier(schema))
        )
    conn.commit()


def snapshot_rows(conn, schema: str) -> list[dict]:
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            sql.SQL("select {} from {} order by instrument_id, dbt_valid_from, dbt_scd_id").format(
                sql.SQL(", ").join(map(sql.Identifier, SNAPSHOT_COLUMNS)),
                sql.Identifier(schema, "master_instrument_snapshot"),
            )
        )
        return [dict(row) for row in cursor.fetchall()]


def current_golden(conn) -> dict:
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            sql.SQL("select {} from {} order by instrument_id").format(
                sql.SQL(", ").join(map(sql.Identifier, BUSINESS_COLUMNS)),
                sql.Identifier("marts", "master_instrument"),
            )
        )
        return {
            row["instrument_id"]: tuple(row[column] for column in BUSINESS_COLUMNS)
            for row in cursor.fetchall()
        }


def snapshot_business(rows: list[dict]) -> dict:
    current = [row for row in rows if row["dbt_valid_to"] is None]
    return {
        row["instrument_id"]: tuple(row[column] for column in BUSINESS_COLUMNS)
        for row in current
    }


def assert_history_invariants(conn, schema: str, rows: list[dict]) -> None:
    scd_ids = [row["dbt_scd_id"] for row in rows]
    if len(scd_ids) != len(set(scd_ids)):
        raise AssertionError(f"{schema}: duplicate dbt_scd_id")

    by_instrument = {}
    for row in rows:
        by_instrument.setdefault(row["instrument_id"], []).append(row)
    with conn.cursor() as cursor:
        cursor.execute("select instrument_id from identity.instrument_identity_registry")
        registry_ids = {row[0] for row in cursor.fetchall()}
    if set(by_instrument) != registry_ids:
        raise AssertionError(f"{schema}: historical UUID set differs from persistent registry")
    for instrument_id, versions in by_instrument.items():
        current = [row for row in versions if row["dbt_valid_to"] is None]
        if len(current) > 1:
            raise AssertionError(f"{schema}: multiple current versions for {instrument_id}")
        ordered = sorted(versions, key=lambda row: (row["dbt_valid_from"], row["dbt_scd_id"]))
        for previous, following in zip(ordered, ordered[1:]):
            if previous["dbt_valid_to"] is None or following["dbt_valid_from"] < previous["dbt_valid_to"]:
                raise AssertionError(f"{schema}: overlapping interval for {instrument_id}")

    if snapshot_business(rows) != current_golden(conn):
        raise AssertionError(f"{schema}: current snapshot does not match master_instrument")


def publication_status(conn) -> str:
    with conn.cursor() as cursor:
        cursor.execute(
            "select publication_status from marts.master_instrument where isin = %s",
            ("ZZ0000000107",),
        )
        return cursor.fetchone()[0]


def scenario(conn, name: str, mutate=None) -> None:
    schema = f"history_phase9_validation_{name}"
    drop_schema(conn, schema)
    run_snapshot(schema)
    initial = snapshot_rows(conn, schema)
    assert_history_invariants(conn, schema, initial)

    run_snapshot(schema)
    replay = snapshot_rows(conn, schema)
    if replay != initial:
        raise AssertionError(f"{name}: repeated snapshot created a duplicate version")
    assert_history_invariants(conn, schema, replay)

    before_status = publication_status(conn) if name == "publication_status_change" else None
    restore = mutate(conn) if mutate else lambda: None
    try:
        if mutate:
            run_dbt(FULL_REBUILD)
            run_snapshot(schema)
        after = snapshot_rows(conn, schema)
        assert_history_invariants(conn, schema, after)
        if mutate and len(after) <= len(initial):
            raise AssertionError(f"{name}: expected a new historical version")
        if name == "publication_status_change":
            after_status = publication_status(conn)
            if before_status == after_status:
                raise AssertionError("publication status did not change")
        print(
            f"PHASE9_SCENARIO {name} initial_versions={len(initial)} "
            f"replay_versions={len(replay)} final_versions={len(after)} "
            f"current_instruments={len(snapshot_business(after))} "
            f"stable_uuids=true invariants=true"
        )
    finally:
        restore()
        if mutate:
            run_dbt(FULL_REBUILD)
        drop_schema(conn, schema)


def publication_status_change(conn):
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            "select * from raw.provider_a_instruments where source_record_id = %s",
            ("000010",),
        )
        original = dict(cursor.fetchone())
        cursor.execute(
            "delete from raw.provider_a_instruments where source_record_id = %s",
            ("000010",),
        )
    conn.commit()

    def restore():
        columns = list(original)
        with conn.cursor() as cursor:
            cursor.execute(
                sql.SQL("insert into {} ({}) values ({})").format(
                    sql.Identifier("raw", "provider_a_instruments"),
                    sql.SQL(", ").join(map(sql.Identifier, columns)),
                    sql.SQL(", ").join(sql.Placeholder() for _ in columns),
                ),
                [original[column] for column in columns],
            )
        conn.commit()

    return restore


def main() -> None:
    with closing(db_connection()) as conn:
        scenario(conn, "attribute_change", scenario_update_name)
        scenario(conn, "priority_change", scenario_priority_change)
        scenario(conn, "publication_status_change", publication_status_change)
        scenario(conn, "initial_and_no_change_replay")
        run_dbt(FULL_REBUILD)


if __name__ == "__main__":
    main()
