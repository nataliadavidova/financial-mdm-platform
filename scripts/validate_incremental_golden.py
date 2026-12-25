#!/usr/bin/env python3
"""Run small, reversible Phase 8 incremental-golden demonstrations.

The script assumes the synthetic baseline has already been loaded and the
Phase 8 incremental table has been initialized. It mutates only rebuildable
raw/configuration tables, compares the full-rebuild output with the parallel
incremental output, restores each mutation, and finishes with a full-refresh
recovery of the incremental table.
"""

from __future__ import annotations

import subprocess
from contextlib import closing
from typing import Callable

import psycopg2
from psycopg2 import sql
from psycopg2.extras import RealDictCursor


FULL_REBUILD = [
    "dbt",
    "run",
    "--select",
    "path:models/staging",
    "path:models/intermediate",
    "path:models/matching",
    "path:models/reference",
    "path:models/survivorship",
    "path:models/marts",
    "--exclude",
    "tag:phase5",
    "tag:phase8",
]
INCREMENTAL_RUN = ["dbt", "run", "--select", "path:models/incremental"]
FINGERPRINT_RUN = [
    "dbt",
    "run",
    "--select",
    "int_incremental_instrument_change_fingerprints",
]
INCREMENTAL_FULL_REFRESH = [
    "dbt",
    "run",
    "--full-refresh",
    "--select",
    "path:models/incremental",
]
PHASE8_TESTS = ["dbt", "test", "--select", "tag:phase8"]

BUSINESS_COLUMNS = (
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
    "created_at",
    "updated_at",
)


def db_connection():
    import os

    conn = psycopg2.connect(
        host=os.getenv("DBT_DB_HOST", "postgres"),
        port=int(os.getenv("DBT_DB_PORT", "5432")),
        dbname=os.environ["DBT_DB_NAME"],
        user=os.environ["DBT_DB_USER"],
        password=os.environ["DBT_DB_PASSWORD"],
    )
    conn.autocommit = True
    return conn


def run_dbt(arguments: list[str]) -> None:
    result = subprocess.run(arguments, text=True, capture_output=True)
    if result.returncode:
        print(result.stdout)
        print(result.stderr)
        raise subprocess.CalledProcessError(result.returncode, arguments)


def fetch_table(cursor, relation: str) -> dict:
    cursor.execute(
        sql.SQL("select {} from {} order by instrument_id").format(
            sql.SQL(", ").join(map(sql.Identifier, BUSINESS_COLUMNS)),
            sql.Identifier("marts", relation),
        )
    )
    return {row["instrument_id"]: tuple(row[column] for column in BUSINESS_COLUMNS) for row in cursor.fetchall()}


def fetch_registry(cursor) -> dict:
    cursor.execute(
        "select instrument_id, isin from identity.instrument_identity_registry order by isin"
    )
    return {row["isin"]: row["instrument_id"] for row in cursor.fetchall()}


def affected_count(cursor) -> int:
    cursor.execute(
        """
        with current as (
            select instrument_id, input_fingerprint
            from marts.int_incremental_instrument_change_fingerprints
        ), prior as (
            select instrument_id, input_fingerprint
            from marts.master_instrument_incremental
        ), affected as (
            select current.instrument_id
            from current
            left join prior using (instrument_id)
            where prior.instrument_id is null
               or prior.input_fingerprint is distinct from current.input_fingerprint
            union
            select prior.instrument_id
            from prior
            left join current using (instrument_id)
            where current.instrument_id is null
        )
        select count(*) from affected
        """
    )
    return cursor.fetchone()["count"]


def insert_row(cursor, table: str, row: dict) -> None:
    columns = list(row)
    cursor.execute(
        sql.SQL("insert into {} ({}) values ({})").format(
            sql.Identifier("raw", table),
            sql.SQL(", ").join(map(sql.Identifier, columns)),
            sql.SQL(", ").join(sql.Placeholder() for _ in columns),
        ),
        [row[column] for column in columns],
    )


def scenario_update_name(conn) -> Callable:
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            "select security_name from raw.provider_a_instruments where source_record_id = %s",
            ("000001",),
        )
        original = cursor.fetchone()["security_name"]
        cursor.execute(
            "update raw.provider_a_instruments set security_name = %s where source_record_id = %s",
            ("Northstar Energy plc (revised)", "000001"),
        )
    conn.commit()

    def restore():
        with conn.cursor() as cursor:
            cursor.execute(
                "update raw.provider_a_instruments set security_name = %s where source_record_id = %s",
                (original, "000001"),
            )
        conn.commit()

    return restore


def scenario_priority_change(conn) -> Callable:
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            """
            select priority_rank
            from raw.survivorship_priority_rules
            where entity_type = 'instrument'
              and attribute_name = 'instrument_name'
              and source_system_code = 'PROVIDER_B'
            """
        )
        original = cursor.fetchone()["priority_rank"]
        cursor.execute(
            """
            update raw.survivorship_priority_rules
            set priority_rank = 0
            where entity_type = 'instrument'
              and attribute_name = 'instrument_name'
              and source_system_code = 'PROVIDER_B'
            """
        )
    conn.commit()

    def restore():
        with conn.cursor() as cursor:
            cursor.execute(
                """
                update raw.survivorship_priority_rules
                set priority_rank = %s
                where entity_type = 'instrument'
                  and attribute_name = 'instrument_name'
                  and source_system_code = 'PROVIDER_B'
                """,
                (original,),
            )
        conn.commit()

    return restore


def scenario_source_withdrawal(conn) -> Callable:
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            "select * from raw.provider_a_instruments where source_record_id = %s",
            ("000001",),
        )
        original = dict(cursor.fetchone())
        cursor.execute(
            "delete from raw.provider_a_instruments where source_record_id = %s",
            ("000001",),
        )
    conn.commit()

    def restore():
        with conn.cursor() as cursor:
            insert_row(cursor, "provider_a_instruments", original)
        conn.commit()

    return restore


def scenario_freshness_expiration(conn) -> Callable:
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        cursor.execute(
            "select source_updated_at from raw.provider_a_instruments where source_record_id = %s",
            ("000001",),
        )
        original = cursor.fetchone()["source_updated_at"]
        cursor.execute(
            "update raw.provider_a_instruments set source_updated_at = %s where source_record_id = %s",
            ("2025-01-01T00:00:00Z", "000001"),
        )
    conn.commit()

    def restore():
        with conn.cursor() as cursor:
            cursor.execute(
                "update raw.provider_a_instruments set source_updated_at = %s where source_record_id = %s",
                (original, "000001"),
            )
        conn.commit()

    return restore


def compare_scenario(conn, name: str, mutate: Callable) -> None:
    with conn.cursor(cursor_factory=RealDictCursor) as cursor:
        before = fetch_table(cursor, "master_instrument")
        registry_before = fetch_registry(cursor)

    restore = mutate(conn)
    try:
        run_dbt(FULL_REBUILD)
        run_dbt(FINGERPRINT_RUN)
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            affected = affected_count(cursor)
            full = fetch_table(cursor, "master_instrument")
            changed = sum(before.get(key) != value for key, value in full.items())
        run_dbt(INCREMENTAL_RUN)
        run_dbt(PHASE8_TESTS)
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            incremental = fetch_table(cursor, "master_instrument_incremental")
            registry_after = fetch_registry(cursor)
        equivalent = full == incremental
        stable_uuids = registry_before == registry_after
        if not equivalent or not stable_uuids:
            raise AssertionError(f"{name}: incremental equivalence or UUID stability failed")
        print(
            f"PHASE8_SCENARIO {name} affected_entities={affected} "
            f"business_rows_changed={changed} full_rows={len(full)} "
            f"incremental_rows={len(incremental)} equivalent=true stable_uuids=true"
        )
    finally:
        restore()
        run_dbt(FULL_REBUILD)
        run_dbt(INCREMENTAL_RUN)


def main() -> None:
    with closing(db_connection()) as conn:
        compare_scenario(conn, "no_change_replay", lambda _conn: lambda: None)
        compare_scenario(conn, "provider_attribute_update", scenario_update_name)
        compare_scenario(conn, "source_priority_change", scenario_priority_change)
        compare_scenario(conn, "source_withdrawal", scenario_source_withdrawal)
        compare_scenario(conn, "freshness_expiration", scenario_freshness_expiration)

        run_dbt(FULL_REBUILD)
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            full = fetch_table(cursor, "master_instrument")
            registry_before = fetch_registry(cursor)
        run_dbt(INCREMENTAL_FULL_REFRESH)
        run_dbt(PHASE8_TESTS)
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            incremental = fetch_table(cursor, "master_instrument_incremental")
            registry_after = fetch_registry(cursor)
        if full != incremental or registry_before != registry_after:
            raise AssertionError("full-refresh recovery failed")
        print(
            f"PHASE8_SCENARIO full_refresh_recovery affected_entities=all "
            f"business_rows_changed=0 full_rows={len(full)} "
            f"incremental_rows={len(incremental)} equivalent=true stable_uuids=true"
        )


if __name__ == "__main__":
    main()
