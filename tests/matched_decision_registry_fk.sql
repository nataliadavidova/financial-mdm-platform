{{ config(tags=['phase5']) }}

select decisions.source_system_code, decisions.source_record_id, decisions.preferred_candidate_instrument_id
from {{ ref('int_instrument_match_decisions') }} decisions
left join {{ source('identity', 'instrument_identity_registry') }} registry
    on registry.instrument_id = decisions.preferred_candidate_instrument_id
where decisions.match_status = 'matched'
  and registry.instrument_id is null
