{{ config(materialized='table') }}

with instrument_quarantine as (
    select
        md5('current_dq|instrument_quarantine|' || source_system_code || '|' || source_record_id)::uuid as dq_issue_id,
        'instrument_quarantine'::text as issue_type,
        'error'::text as severity,
        true as is_blocking,
        source_system_code,
        source_dataset,
        source_record_id,
        provider_instrument_id,
        null::uuid as instrument_id,
        null::text as attribute_name,
        quarantine_reason as issue_reason,
        'PHASE4_INSTRUMENT_QUARANTINE'::text as rule_code,
        source_observed_at,
        reference_timestamp as updated_at
    from {{ ref('int_instrument_quarantine') }}
), listing_quarantine as (
    select
        md5('current_dq|listing_quarantine|' || source_system_code || '|' || source_listing_id)::uuid as dq_issue_id,
        'listing_quarantine'::text as issue_type,
        'error'::text as severity,
        true as is_blocking,
        source_system_code,
        source_dataset,
        source_listing_id as source_record_id,
        provider_instrument_id,
        null::uuid as instrument_id,
        null::text as attribute_name,
        quarantine_reason as issue_reason,
        'PHASE4_LISTING_QUARANTINE'::text as rule_code,
        source_observed_at,
        null::timestamptz as updated_at
    from {{ ref('int_listing_quarantine') }}
), matching_queue as (
    select
        md5('current_dq|matching_queue|' || source_system_code || '|' || source_record_id)::uuid as dq_issue_id,
        'matching_queue'::text as issue_type,
        case when queue_status = 'ambiguous' then 'review' else 'error' end as severity,
        true as is_blocking,
        source_system_code,
        source_dataset,
        source_record_id,
        provider_instrument_id,
        null::uuid as instrument_id,
        null::text as attribute_name,
        decision_reason as issue_reason,
        case when queue_status = 'ambiguous'
            then 'PHASE5_AMBIGUOUS_MATCH'
            else 'PHASE5_UNRESOLVED_MATCH'
        end as rule_code,
        null::timestamptz as source_observed_at,
        null::timestamptz as updated_at
    from {{ ref('int_instrument_matching_queue') }}
), survivorship_conflicts as (
    select
        md5('current_dq|survivorship_conflict|' || instrument_id::text || '|' || attribute_name)::uuid as dq_issue_id,
        'survivorship_conflict'::text as issue_type,
        case when conflict_severity = 'critical' then 'critical' else 'warning' end as severity,
        conflict_severity = 'critical' as is_blocking,
        null::text as source_system_code,
        null::text as source_dataset,
        null::text as source_record_id,
        null::text as provider_instrument_id,
        instrument_id,
        attribute_name,
        conflict_reason || ' Values: ' || eligible_values as issue_reason,
        case when conflict_severity = 'critical'
            then 'PHASE6_CRITICAL_ATTRIBUTE_CONFLICT'
            else 'PHASE6_NONCRITICAL_ATTRIBUTE_CONFLICT'
        end as rule_code,
        null::timestamptz as source_observed_at,
        null::timestamptz as updated_at
    from {{ ref('int_attribute_conflicts') }}
), publication_exceptions as (
    select
        md5('current_dq|publication_exception|' || instrument_id::text)::uuid as dq_issue_id,
        'publication_exception'::text as issue_type,
        'critical'::text as severity,
        true as is_blocking,
        null::text as source_system_code,
        null::text as source_dataset,
        null::text as source_record_id,
        null::text as provider_instrument_id,
        instrument_id,
        null::text as attribute_name,
        publication_exception_reason as issue_reason,
        'PHASE6_PUBLICATION_BLOCKED'::text as rule_code,
        null::timestamptz as source_observed_at,
        updated_at
    from {{ ref('instrument_publication_exceptions') }}
)
select * from instrument_quarantine
union all select * from listing_quarantine
union all select * from matching_queue
union all select * from survivorship_conflicts
union all select * from publication_exceptions
