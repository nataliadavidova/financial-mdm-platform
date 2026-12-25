#!/usr/bin/env python3
"""Apply deterministic Phase 5 identity assignments to persistent PostgreSQL state.

This script is intentionally outside the dbt model graph. It reads the
rebuildable Phase 4 accepted observations and updates only the database-owned
identity schema in one transaction. It never deletes or recreates registry
state.
"""

from __future__ import annotations

import json
import os
import uuid
from collections import defaultdict
from datetime import datetime, timezone

import psycopg2
from psycopg2.extras import RealDictCursor, register_uuid


DBT_SCHEMA = os.getenv("DBT_DB_SCHEMA", "analytics")


def connection():
    conn = psycopg2.connect(
        host=os.getenv("DBT_DB_HOST", "postgres"),
        port=int(os.getenv("DBT_DB_PORT", "5432")),
        dbname=os.getenv("DBT_DB_NAME", "financial_mdm"),
        user=os.getenv("DBT_DB_USER", "financial_mdm"),
        password=os.environ["DBT_DB_PASSWORD"],
    )
    register_uuid(conn_or_curs=conn)
    return conn


def ensure_identity_schema(cursor) -> None:
    cursor.execute("CREATE SCHEMA IF NOT EXISTS identity")
    cursor.execute(
        """
        CREATE TABLE IF NOT EXISTS identity.instrument_identity_registry (
            instrument_id uuid PRIMARY KEY,
            identity_key text NOT NULL UNIQUE,
            isin varchar(12) UNIQUE,
            identity_method text NOT NULL,
            identity_status text NOT NULL DEFAULT 'active',
            created_at timestamptz NOT NULL DEFAULT now(),
            updated_at timestamptz NOT NULL DEFAULT now(),
            CONSTRAINT instrument_identity_registry_status_check
                CHECK (identity_status IN ('active', 'retired', 'quarantined')),
            CONSTRAINT instrument_identity_registry_method_check
                CHECK (identity_method IN ('isin_exact', 'reviewed_no_isin')),
            CONSTRAINT instrument_identity_registry_evidence_check
                CHECK (
                    (identity_method = 'isin_exact' AND isin IS NOT NULL)
                    OR (identity_method = 'reviewed_no_isin' AND isin IS NULL)
                )
        )
        """
    )
    cursor.execute(
        """
        ALTER TABLE identity.instrument_identity_registry
        ALTER COLUMN isin DROP NOT NULL
        """
    )
    cursor.execute(
        """
        DO $$
        BEGIN
            ALTER TABLE identity.instrument_identity_registry
            ADD CONSTRAINT instrument_identity_registry_evidence_check
            CHECK (
                (identity_method = 'isin_exact' AND isin IS NOT NULL)
                OR (identity_method = 'reviewed_no_isin' AND isin IS NULL)
            );
        EXCEPTION WHEN duplicate_object THEN
            NULL;
        END $$
        """
    )
    cursor.execute(
        """
        CREATE TABLE IF NOT EXISTS identity.instrument_source_mapping (
            mapping_id uuid PRIMARY KEY,
            source_system_code text NOT NULL,
            source_instrument_id text NOT NULL,
            instrument_id uuid NOT NULL
                REFERENCES identity.instrument_identity_registry (instrument_id),
            mapping_status text NOT NULL DEFAULT 'confirmed',
            mapping_method text NOT NULL,
            source_isin varchar(12),
            confirmed_at timestamptz NOT NULL DEFAULT now(),
            last_seen_at timestamptz,
            created_at timestamptz NOT NULL DEFAULT now(),
            updated_at timestamptz NOT NULL DEFAULT now(),
            CONSTRAINT instrument_source_mapping_status_check
                CHECK (mapping_status IN ('confirmed', 'revoked')),
            CONSTRAINT instrument_source_mapping_method_check
                CHECK (mapping_method IN ('isin_exact', 'isin_exact_registry', 'manual_review')),
            CONSTRAINT instrument_source_mapping_source_key_unique
                UNIQUE (source_system_code, source_instrument_id)
        )
        """
    )


def apply_registry() -> dict[str, int]:
    counters = defaultdict(int)
    now = datetime.now(timezone.utc)
    with connection() as conn:
        with conn.cursor(cursor_factory=RealDictCursor) as cursor:
            ensure_identity_schema(cursor)

            cursor.execute(
                f"""
                select source_system_code, provider_instrument_id, isin_normalized, isin_status
                from {DBT_SCHEMA}.int_instrument_observations
                order by source_system_code, provider_instrument_id
                """
            )
            accepted = cursor.fetchall()

            cursor.execute(
                f"""
                select source_system_code, provider_instrument_id, isin_normalized
                from {DBT_SCHEMA}.int_instrument_normalized
                where provider_instrument_id is not null
                  and isin_status = 'valid'
                group by source_system_code, provider_instrument_id, isin_normalized
                """
            )
            evidence = defaultdict(set)
            for row in cursor.fetchall():
                evidence[(row["source_system_code"], row["provider_instrument_id"])].add(row["isin_normalized"])
            contradictory_keys = {key for key, isins in evidence.items() if len(isins) > 1}
            counters["contradictory_source_keys"] = len(contradictory_keys)

            cursor.execute(
                """
                select instrument_id, identity_key, isin, identity_status
                from identity.instrument_identity_registry
                """
            )
            registry_by_isin = {row["isin"]: row for row in cursor.fetchall()}
            registry_by_id = {row["instrument_id"]: row for row in registry_by_isin.values()}

            cursor.execute(
                """
                select mapping_id, source_system_code, source_instrument_id, instrument_id,
                       mapping_status, source_isin
                from identity.instrument_source_mapping
                """
            )
            mappings = {
                (row["source_system_code"], row["source_instrument_id"]): row
                for row in cursor.fetchall()
            }

            for row in accepted:
                source_key = (row["source_system_code"], row["provider_instrument_id"])
                incoming_isin = row["isin_normalized"] if row["isin_status"] == "valid" else None
                existing_mapping = mappings.get(source_key)

                if existing_mapping and existing_mapping["mapping_status"] == "confirmed":
                    mapped_registry = registry_by_id[existing_mapping["instrument_id"]]
                    if source_key in contradictory_keys or (
                        incoming_isin is not None and incoming_isin != mapped_registry["isin"]
                    ):
                        counters["mapping_conflicts"] += 1
                        continue
                    cursor.execute(
                        """
                        update identity.instrument_source_mapping
                        set last_seen_at = %s, updated_at = %s
                        where mapping_id = %s
                        """,
                        (now, now, existing_mapping["mapping_id"]),
                    )
                    counters["confirmed_mappings_reused"] += 1
                    continue

                if incoming_isin is None:
                    counters["accepted_without_valid_isin"] += 1
                    continue

                registered = registry_by_isin.get(incoming_isin)
                reused_registry = registered is not None
                if registered is None:
                    instrument_id = uuid.uuid4()
                    identity_key = f"isin:{incoming_isin}"
                    cursor.execute(
                        """
                        insert into identity.instrument_identity_registry
                            (instrument_id, identity_key, isin, identity_method, identity_status,
                             created_at, updated_at)
                        values (%s, %s, %s, 'isin_exact', 'active', %s, %s)
                        """,
                        (instrument_id, identity_key, incoming_isin, now, now),
                    )
                    registered = {
                        "instrument_id": instrument_id,
                        "identity_key": identity_key,
                        "isin": incoming_isin,
                        "identity_status": "active",
                    }
                    registry_by_isin[incoming_isin] = registered
                    registry_by_id[instrument_id] = registered
                    counters["new_identities_created"] += 1
                else:
                    counters["registered_identities_reused"] += 1

                mapping_id = uuid.uuid4()
                cursor.execute(
                    """
                    insert into identity.instrument_source_mapping
                        (mapping_id, source_system_code, source_instrument_id,
                         instrument_id, mapping_status, mapping_method, source_isin,
                         confirmed_at, last_seen_at, created_at, updated_at)
                    values (%s, %s, %s, %s, 'confirmed', %s, %s, %s, %s, %s, %s)
                    on conflict (source_system_code, source_instrument_id) do nothing
                    """,
                    (
                        mapping_id,
                        row["source_system_code"],
                        row["provider_instrument_id"],
                        registered["instrument_id"],
                        "isin_exact_registry" if reused_registry else "isin_exact",
                        incoming_isin,
                        now,
                        now,
                        now,
                        now,
                    ),
                )
                if cursor.rowcount:
                    counters["new_confirmed_mappings"] += 1
                    mappings[source_key] = {
                        "mapping_id": mapping_id,
                        "source_system_code": row["source_system_code"],
                        "source_instrument_id": row["provider_instrument_id"],
                        "instrument_id": registered["instrument_id"],
                        "mapping_status": "confirmed",
                        "source_isin": incoming_isin,
                    }
                else:
                    counters["mapping_insert_races_or_replays"] += 1

            counters["accepted_observations_seen"] = len(accepted)
        conn.commit()
    return dict(counters)


if __name__ == "__main__":
    print(json.dumps(apply_registry(), sort_keys=True))
