{{ config(tags=['phase9']) }}

with ordered as (
    select
        instrument_id,
        dbt_scd_id,
        dbt_valid_from,
        dbt_valid_to,
        lag(dbt_valid_to) over (
            partition by instrument_id
            order by dbt_valid_from, dbt_scd_id
        ) as previous_valid_to
    from {{ ref('master_instrument_snapshot') }}
)
select instrument_id, dbt_scd_id, dbt_valid_from, previous_valid_to
from ordered
where previous_valid_to is not null
  and dbt_valid_from < previous_valid_to
