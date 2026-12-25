{{ config(materialized='table') }}

with decisions as (
    select * from {{ ref('int_instrument_match_decisions') }}
), parameters as (
    select max(config_value)::timestamptz as as_of_timestamp
    from {{ ref('normalization_config') }}
    where config_key = 'reference_timestamp'
)
select
    md5(source_system_code || '|' || provider_instrument_id)::uuid as instrument_crosswalk_id,
    source_system_code,
    source_record_id,
    provider_instrument_id as source_instrument_id,
    isin_normalized as source_isin,
    case
        when match_status = 'matched' then preferred_candidate_instrument_id
        else null::uuid
    end as matched_instrument_id,
    match_status,
    case
        when decision_reason = 'isin_exact' then 'isin_exact'
        when decision_reason = 'confirmed_source_mapping_reused' then 'confirmed_source_mapping'
        else null
    end as match_method,
    match_confidence::numeric(5,4) as match_confidence,
    candidate_count,
    candidate_instrument_ids,
    decision_reason as resolution_note,
    as_of_timestamp as updated_at
from decisions
cross join parameters
