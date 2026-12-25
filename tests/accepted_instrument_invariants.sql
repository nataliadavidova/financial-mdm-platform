select source_system_code, source_record_id, provider_instrument_id
from {{ ref('int_instrument_observations') }}
where provider_instrument_id is null
   or canonical_instrument_type is null
   or record_disposition <> 'accepted'
