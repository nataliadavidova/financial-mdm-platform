{{ config(tags=['phase5']) }}

with scenario_checks as (
    select
        'EXACT_ISIN_NORTHSTAR' as scenario_id,
        (select count(*) from {{ ref('int_instrument_match_decisions') }}
         where isin_normalized = 'ZZ0000000016'
           and match_status = 'matched'
           and decision_reason in ('isin_exact', 'confirmed_source_mapping_reused')) = 3 as observed
    union all
    select
        'MISSING_ISIN_REVIEW',
        (select count(*) from {{ ref('int_instrument_match_decisions') }}
         where source_system_code = 'PROVIDER_B'
           and source_record_id = 'B-000003'
           and match_status = 'unresolved'
           and decision_reason = 'missing_or_invalid_isin_requires_review') = 1
    union all
    select
        'INVALID_ISIN_REVIEW',
        (select count(*) from {{ ref('int_instrument_match_decisions') }}
         where source_system_code = 'PROVIDER_A'
           and source_record_id = '000028'
           and match_status = 'unresolved'
           and isin_status = 'invalid') = 1
        and (select count(*) from {{ ref('int_instrument_match_decisions') }}
             where source_system_code = 'PROVIDER_C'
               and source_record_id = 'C-000007'
               and match_status = 'unresolved'
               and isin_status = 'invalid') = 1
    union all
    select
        'AMBIGUOUS_UNION_RAIL',
        (select count(*) from {{ ref('int_instrument_match_decisions') }}
         where source_system_code = 'PROVIDER_B'
           and source_record_id = 'B-000021'
           and match_status = 'ambiguous'
           and candidate_count = 2) = 1
        and (select count(*) from {{ ref('int_instrument_quarantine') }}
             where source_system_code = 'PROVIDER_B'
               and source_record_id = 'B-000022'
               and quarantine_reason = 'missing_external_instrument_id') = 1
    union all
    select
        'NO_FABRICATED_QUEUE_IDS',
        (select count(*) from {{ ref('instrument_crosswalk') }}
         where match_status in ('unresolved', 'ambiguous')
           and matched_instrument_id is not null) = 0
)
select scenario_id
from scenario_checks
where not observed
