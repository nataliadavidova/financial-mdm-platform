{{ config(tags=['phase5']) }}

select instrument_crosswalk_id, source_system_code, source_instrument_id, matched_instrument_id
from {{ ref('instrument_crosswalk') }}
where match_status in ('unresolved', 'ambiguous')
  and matched_instrument_id is not null
