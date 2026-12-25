select
    source_system_code,
    source_listing_id,
    count(*) as row_count
from {{ ref('int_listing_observations') }}
group by source_system_code, source_listing_id
having count(*) > 1
