{{ config(tags=['phase6']) }}

select instrument_id
from {{ ref('master_instrument') }}
where publication_status = 'published'
  and (
      instrument_name is null
      or instrument_type is null
      or instrument_status is null
      or (instrument_type = 'bond' and maturity_date is null)
  )
