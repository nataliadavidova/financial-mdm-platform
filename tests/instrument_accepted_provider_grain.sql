select
    source_system_code,
    provider_instrument_id,
    count(*) as row_count
from {{ ref('int_instrument_observations') }}
group by source_system_code, provider_instrument_id
having count(*) > 1
