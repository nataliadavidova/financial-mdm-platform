{{ config(materialized='table') }}

select
    instrument_id,
    isin,
    publication_exception_reason,
    'current_golden_record_not_published'::text as exception_type,
    updated_at
from {{ ref('master_instrument') }}
where publication_status = 'publication_exception'
