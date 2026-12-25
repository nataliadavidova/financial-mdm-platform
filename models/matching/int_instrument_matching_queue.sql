{{ config(materialized='view') }}

select
    source_system_code,
    source_dataset,
    source_record_id,
    provider_instrument_id,
    isin_normalized,
    isin_status,
    instrument_name,
    issuer_name,
    canonical_instrument_type,
    match_status as queue_status,
    decision_reason,
    mapping_conflict,
    candidate_count,
    candidate_instrument_ids,
    candidate_reasons
from {{ ref('int_instrument_match_decisions') }}
where match_status <> 'matched'
