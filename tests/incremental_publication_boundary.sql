{{ config(tags=['phase8']) }}

select incremental.instrument_id
from {{ ref('master_instrument_incremental') }} incremental
join {{ ref('instrument_publication_exceptions') }} exceptions using (instrument_id)
where incremental.publication_status = 'published'
