{{ config(tags=['phase7']) }}

select instrument_crosswalk_id, match_status, matched_instrument_id
from {{ ref('instrument_crosswalk') }}
where (match_status = 'matched' and matched_instrument_id is null)
   or (match_status in ('unresolved', 'ambiguous') and matched_instrument_id is not null)
