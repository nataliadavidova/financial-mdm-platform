{{ config(materialized='view') }}

with unioned as (
    select * from {{ ref('stg_provider_a_listings') }}
    union all
    select * from {{ ref('stg_provider_b_listings') }}
    union all
    select * from {{ ref('stg_provider_c_listings') }}
), currency_map as (
    select
        upper(source_system_code) as source_system_code,
        upper(source_currency_code) as source_currency_code,
        upper(canonical_currency_code) as canonical_currency_code
    from {{ ref('currency_mappings') }}
), classified as (
    select
        u.*,
        cu.canonical_currency_code as canonical_trading_currency_code,
        case
            when u.provider_instrument_id is null then 'missing_external_instrument_id'
            when cu.canonical_currency_code is null then 'unmapped_trading_currency'
            else null
        end as quarantine_reason,
        concat(
            u.source_system_code,
            '|',
            coalesce(u.source_listing_id, 'MISSING:' || u.source_row_hash)
        ) as duplicate_group_key
    from unioned u
    left join currency_map cu
        on cu.source_system_code = u.source_system_code
        and cu.source_currency_code = u.trading_currency_code
), ranked as (
    select
        classified.*,
        count(*) over (partition by duplicate_group_key) as duplicate_count,
        row_number() over (
            partition by duplicate_group_key
            order by source_observed_at desc nulls last, source_listing_id, source_row_hash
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
