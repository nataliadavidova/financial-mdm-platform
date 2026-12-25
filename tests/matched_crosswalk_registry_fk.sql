{{ config(tags=['phase7']) }}

select x.source_system_code, x.source_record_id, x.matched_instrument_id
from {{ ref('instrument_crosswalk') }} x
left join {{ source('identity', 'instrument_identity_registry') }} r
  on r.instrument_id = x.matched_instrument_id
where x.match_status = 'matched'
  and r.instrument_id is null
