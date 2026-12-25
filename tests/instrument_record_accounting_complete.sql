with expected as (
    select count(*) as row_count
    from {{ ref('stg_provider_a_instruments') }}
    union all
    select count(*) from {{ ref('stg_provider_b_instruments') }}
    union all
    select count(*) from {{ ref('stg_provider_c_instruments') }}
), actual as (
    select count(*) as row_count
    from {{ ref('int_instrument_record_accounting') }}
)
select
    e.row_count as expected_row_count,
    a.row_count as actual_row_count
from (select sum(row_count) as row_count from expected) e
cross join actual a
where e.row_count <> a.row_count
