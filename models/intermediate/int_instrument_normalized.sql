{{ config(materialized='view') }}

with unioned as (
    select * from {{ ref('stg_provider_a_instruments') }}
    union all
    select * from {{ ref('stg_provider_b_instruments') }}
    union all
    select * from {{ ref('stg_provider_c_instruments') }}
), classification_map as (
    select
        upper(source_system_code) as source_system_code,
        upper(source_classification) as source_classification,
        upper(canonical_instrument_type) as canonical_instrument_type
    from {{ ref('classification_mappings') }}
), currency_map as (
    select
        upper(source_system_code) as source_system_code,
        upper(source_currency_code) as source_currency_code,
        upper(canonical_currency_code) as canonical_currency_code
    from {{ ref('currency_mappings') }}
), normalization_parameters as (
    select
        max(case when config_key = 'reference_timestamp' then config_value end)::timestamptz as reference_timestamp,
        max(case when config_key = 'stale_after_days' then config_value end)::integer as stale_after_days
    from {{ ref('normalization_config') }}
), classified as (
    select
        u.*,
        cm.canonical_instrument_type,
        cu.canonical_currency_code,
        p.reference_timestamp,
        p.stale_after_days,
        case
            when u.provider_instrument_id is null then 'missing_external_instrument_id'
            when cm.canonical_instrument_type is null then 'unmapped_classification'
            else null
        end as quarantine_reason,
        concat(
            u.source_system_code,
            '|',
            coalesce(
                u.provider_instrument_id,
                'MISSING:' || coalesce(u.source_record_id, 'NO_SOURCE_ID') || ':' || u.source_row_hash
            )
        ) as duplicate_group_key,
        case
            when u.source_observed_at is not null
                and u.source_observed_at < p.reference_timestamp - (p.stale_after_days * interval '1 day')
                then true
            else false
        end as is_stale
    from unioned u
    left join classification_map cm
        on cm.source_system_code = u.source_system_code
        and cm.source_classification = u.classification_raw
    left join currency_map cu
        on cu.source_system_code = u.source_system_code
        and cu.source_currency_code = u.issue_currency_code
    cross join normalization_parameters p
), ranked as (
    select
        classified.*,
        count(*) over (partition by duplicate_group_key) as duplicate_count,
        row_number() over (
            partition by duplicate_group_key
            order by source_observed_at desc nulls last, source_record_id, source_row_hash
        ) as duplicate_rank
    from classified
)
select
    ranked.*,
    case
        when duplicate_rank > 1 then 'duplicate'
        when quarantine_reason is not null then 'quarantined'
        else 'accepted'
    end as record_disposition
from ranked
