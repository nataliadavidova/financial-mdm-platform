{{ config(tags=['phase6']) }}

select coalesce(r.instrument_id, g.instrument_id) as instrument_id
from {{ source('identity', 'instrument_identity_registry') }} r
full outer join {{ ref('master_instrument') }} g using (instrument_id)
where r.instrument_id is null
   or g.instrument_id is null
