{{ config(tags=['phase8']) }}

select incremental.instrument_id
from {{ ref('master_instrument_incremental') }} incremental
left join {{ source('identity', 'instrument_identity_registry') }} registry
  on registry.instrument_id = incremental.instrument_id
where registry.instrument_id is null
