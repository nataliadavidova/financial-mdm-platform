{{ config(tags=['phase9']) }}

select instrument_id
from {{ ref('master_instrument_snapshot') }}
group by instrument_id
having count(*) filter (where dbt_valid_to is null) > 1
