{{ config(materialized='view', tags=['phase8']) }}

/*
   This is deliberately a complete current-state fingerprint scan for the MVP.
   It demonstrates affected-entity detection, but it is not an optimized CDC
   implementation. A production design could replace this scan with source
   change batches or durable observation-level change watermarks.
*/
with registry as (
    select instrument_id
    from {{ source('identity', 'instrument_identity_registry') }}
    where identity_status = 'active'
), candidate_state as (
    select
        instrument_id,
        md5(
            string_agg(
                concat_ws(
                    '|',
                    source_system_code,
                    source_record_id,
                    provider_instrument_id,
                    attribute_name,
                    coalesce(source_row_hash, ''),
                    coalesce(source_observed_at::text, ''),
                    coalesce(normalized_value, ''),
                    coalesce(value_is_fresh::text, ''),
                    coalesce(is_eligible::text, '')
                ),
                '||' order by source_system_code, source_record_id,
                    provider_instrument_id, attribute_name, source_row_hash
            )
        ) as candidate_fingerprint
    from {{ ref('int_attribute_candidate_evaluations') }}
    group by instrument_id
), decision_state as (
    select
        preferred_candidate_instrument_id as instrument_id,
        md5(
            string_agg(
                concat_ws(
                    '|',
                    source_system_code,
                    source_record_id,
                    provider_instrument_id,
                    match_status,
                    decision_reason,
                    candidate_count::text,
                    candidate_instrument_ids::text
                ),
                '||' order by source_system_code, source_record_id, provider_instrument_id
            )
        ) as decision_fingerprint
    from {{ ref('int_instrument_match_decisions') }}
    where preferred_candidate_instrument_id is not null
    group by preferred_candidate_instrument_id
), rules as (
    select md5(
        string_agg(
            concat_ws(
                '|',
                entity_type,
                attribute_name,
                source_system_code,
                priority_rank::text,
                freshness_days::text,
                is_critical::text,
                nulls_allowed::text,
                validity_rule,
                is_active::text
            ),
            '||' order by entity_type, attribute_name, source_system_code
        )
    ) as rules_fingerprint
    from {{ ref('attribute_source_priority') }}
), parameters as (
    select
        max(config_value) filter (where config_key = 'reference_timestamp') as reference_timestamp,
        md5(string_agg(config_key || '=' || config_value, '||' order by config_key)) as parameters_fingerprint
    from {{ ref('normalization_config') }}
), current_state as (
    select
        registry.instrument_id,
        coalesce(candidate_state.candidate_fingerprint, md5('no_current_matched_candidates')) as candidate_fingerprint,
        coalesce(decision_state.decision_fingerprint, md5('no_current_matched_decisions')) as decision_fingerprint,
        rules.rules_fingerprint,
        parameters.parameters_fingerprint,
        parameters.reference_timestamp
    from registry
    cross join rules
    cross join parameters
    left join candidate_state using (instrument_id)
    left join decision_state using (instrument_id)
)
select
    instrument_id,
    md5(
        instrument_id::text || '|' || candidate_fingerprint || '|' ||
        decision_fingerprint || '|' || rules_fingerprint || '|' ||
        parameters_fingerprint || '|' || coalesce(reference_timestamp, '')
    ) as input_fingerprint,
    reference_timestamp
from current_state
