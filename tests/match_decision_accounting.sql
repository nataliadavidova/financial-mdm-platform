{{ config(tags=['phase5']) }}

with accepted as (
    select count(*) as row_count
    from {{ ref('int_instrument_observations') }}
), decisions as (
    select count(*) as row_count
    from {{ ref('int_instrument_match_decisions') }}
)
select accepted.row_count as accepted_count, decisions.row_count as decision_count
from accepted
cross join decisions
where accepted.row_count <> decisions.row_count
