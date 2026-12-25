{{ config(materialized='view') }}

with instrument_types as (
    select instrument_id, max(canonical_instrument_type) as canonical_instrument_type
    from {{ ref('int_matched_attribute_candidates') }}
    group by instrument_id
), instruments as (
    select instrument_id
    from {{ source('identity', 'instrument_identity_registry') }}
    where identity_status = 'active'
), attributes as (
    select distinct entity_type, attribute_name, is_critical, nulls_allowed
    from {{ ref('attribute_source_priority') }}
    where entity_type = 'instrument' and is_active
), domains as (
    select instruments.instrument_id,
           attributes.attribute_name,
           attributes.is_critical,
           attributes.nulls_allowed,
           instrument_types.canonical_instrument_type
    from instruments
    cross join attributes
    left join instrument_types using (instrument_id)
), winners as (
    select ranked.*
    from {{ ref('int_ranked_attribute_candidates') }} ranked
    where ranked.is_top_eligible_candidate
), conflicts as (
    select * from {{ ref('int_attribute_conflicts') }}
)
select
    domains.instrument_id,
    domains.attribute_name,
    domains.is_critical,
    domains.nulls_allowed,
    case
        when domains.attribute_name = 'maturity_date'
         and domains.canonical_instrument_type <> 'BOND'
            then 'not_applicable'
        when conflicts.conflict_severity = 'critical'
            then 'critical_conflict'
        when winners.candidate_id is not null
            then 'selected'
        else 'no_eligible_candidate'
    end as selection_status,
    case when conflicts.conflict_severity = 'critical' then null::uuid else winners.candidate_id end as selected_candidate_id,
    case when conflicts.conflict_severity = 'critical' then null else winners.source_system_code end as selected_source_system_code,
    case when conflicts.conflict_severity = 'critical' then null else winners.source_record_id end as selected_source_record_id,
    case when conflicts.conflict_severity = 'critical' then null else winners.source_raw_value end as selected_raw_value,
    case when conflicts.conflict_severity = 'critical' then null else winners.normalized_value end as selected_normalized_value,
    case when conflicts.conflict_severity = 'critical' then null else winners.source_observed_at end as selected_source_observed_at,
    case when winners.candidate_id is not null and conflicts.conflict_severity is null
        then 'priority_rank_then_freshness_then_source_record_id_then_source_row_hash'
        else null
    end as applied_rule,
    case
        when domains.attribute_name = 'maturity_date'
         and domains.canonical_instrument_type <> 'BOND'
            then 'Maturity is not applicable to an equity.'
        when conflicts.conflict_severity = 'critical'
            then conflicts.conflict_reason
        when winners.candidate_id is not null
            then winners.source_system_code || ' selected at priority rank '
                 || winners.priority_rank::text || ' after validity and freshness checks.'
        else 'No eligible non-null valid candidate met the configured rule.'
    end as selection_rationale,
    conflicts.eligible_values as conflict_values
from domains
left join winners
  on winners.instrument_id = domains.instrument_id
 and winners.attribute_name = domains.attribute_name
left join conflicts
  on conflicts.instrument_id = domains.instrument_id
 and conflicts.attribute_name = domains.attribute_name
