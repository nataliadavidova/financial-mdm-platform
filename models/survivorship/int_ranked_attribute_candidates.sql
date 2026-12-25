{{ config(materialized='view') }}

with candidates as (
    select *
    from {{ ref('int_eligible_attribute_candidates') }}
), ranked_eligible as (
    select
        candidates.*,
        row_number() over (
            partition by instrument_id, attribute_name
            order by priority_rank, source_observed_at desc nulls last,
                     source_record_id, source_row_hash
        ) as eligible_rank
    from candidates
), all_candidates as (
    select *
    from {{ ref('int_matched_attribute_candidates') }}
)
select
    all_candidates.*,
    rules.priority_rank,
    rules.freshness_days,
    rules.is_critical,
    rules.nulls_allowed,
    rules.validity_rule,
    rules.rule_note,
    eligible.value_is_valid,
    eligible.value_is_fresh,
    eligible.is_eligible,
    eligible.rejection_reason,
    ranked.eligible_rank,
    case when ranked.eligible_rank = 1 then true else false end as is_top_eligible_candidate
from all_candidates
join {{ ref('attribute_source_priority') }} rules
  on rules.entity_type = 'instrument'
 and rules.attribute_name = all_candidates.attribute_name
 and rules.source_system_code = all_candidates.source_system_code
 and rules.is_active
left join {{ ref('int_attribute_candidate_evaluations') }} eligible
  on eligible.candidate_id = all_candidates.candidate_id
left join ranked_eligible ranked
  on ranked.candidate_id = all_candidates.candidate_id
