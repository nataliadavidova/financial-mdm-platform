{{ config(tags=['phase7']) }}

with checks as (
    select
        exists (
            select 1
            from {{ ref('int_instrument_matching_queue') }}
            where source_system_code = 'PROVIDER_B'
              and source_record_id = 'B-000021'
              and queue_status = 'ambiguous'
        ) as union_rail_remains_review,
        exists (
            select 1
            from {{ ref('current_data_quality_issues') }}
            where issue_type = 'publication_exception'
              and issue_reason like '%critical_conflict%'
        ) as critical_exceptions_visible,
        not exists (
            select 1
            from {{ ref('published_instruments') }}
            where isin = 'ZZ0000000107'
        ) as juniper_not_published
)
select 'phase7_expected_scenario_failed' as failure
from checks
where not (union_rail_remains_review and critical_exceptions_visible and juniper_not_published)
