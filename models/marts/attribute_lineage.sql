{{ config(materialized='table') }}

with ranked as (
    select *
    from {{ ref('int_ranked_attribute_candidates') }}
), selections as (
    select *
    from {{ ref('int_winning_attribute_values') }}
), golden as (
    select instrument_id, publication_status
    from {{ ref('master_instrument') }}
), source_systems as (
    select source_system_id, source_system_code
    from {{ ref('source_system') }}
)
select
    md5('attribute_lineage|' || ranked.candidate_id::text)::uuid as attribute_lineage_id,
    ranked.instrument_id,
    ranked.attribute_name,
    source_systems.source_system_id,
    ranked.source_system_code,
    ranked.source_record_id,
    ranked.provider_instrument_id as source_instrument_id,
    ranked.source_attribute_name,
    ranked.source_raw_value,
    ranked.normalized_value,
    ranked.source_observed_at,
    ranked.is_eligible,
    ranked.eligible_rank as candidate_rank,
    case
        when selections.selection_status = 'selected'
         and ranked.is_top_eligible_candidate then true
        else false
    end as is_selected,
    ranked.priority_rank,
    ranked.freshness_days,
    ranked.validity_rule,
    case
        when selections.selection_status = 'critical_conflict'
         and ranked.is_eligible then 'critical_conflict'
        when selections.selection_status = 'selected'
         and ranked.is_top_eligible_candidate then null
        when not ranked.is_eligible then ranked.rejection_reason
        when selections.selection_status = 'not_applicable' then 'not_applicable_to_equity'
        else 'lower_priority_or_deterministic_tie_break'
    end as rejection_reason,
    case
        when selections.selection_status = 'selected'
         and ranked.is_top_eligible_candidate
            then selections.applied_rule
        else 'validity_freshness_priority_review'
    end as applied_rule,
    case
        when selections.selection_status = 'selected'
         and ranked.is_top_eligible_candidate
            then selections.selection_rationale
        when selections.selection_status = 'critical_conflict'
         and ranked.is_eligible
            then selections.selection_rationale
        when not ranked.is_eligible
            then 'Rejected: ' || coalesce(ranked.rejection_reason, 'not eligible') || '.'
        else 'Rejected: a higher-ranked eligible candidate was selected.'
    end as selection_rationale,
    golden.publication_status,
    '2026-12-18T00:00:00Z'::timestamptz as created_at
from ranked
join selections
  on selections.instrument_id = ranked.instrument_id
 and selections.attribute_name = ranked.attribute_name
join source_systems
  on source_systems.source_system_code = ranked.source_system_code
join golden
  on golden.instrument_id = ranked.instrument_id
