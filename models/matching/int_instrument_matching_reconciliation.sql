{{ config(materialized='view') }}

select
    match_status,
    decision_reason,
    count(*) as observation_count,
    count(*) filter (where candidate_count > 0) as observations_with_candidates,
    count(*) filter (where mapping_conflict) as conflicting_observations
from {{ ref('int_instrument_match_decisions') }}
group by match_status, decision_reason
