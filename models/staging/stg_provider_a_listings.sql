{{ config(materialized='view') }}

with source as (
    select * from {{ ref('provider_a_listings') }}
)
select
    'PROVIDER_A'::text as source_system_code,
    'provider_a_listings'::text as source_dataset,
    {{ blank_to_null('source_listing_record_id') }} as source_listing_id,
    source_listing_record_id::text as source_listing_id_raw,
    {{ blank_to_null('provider_instrument_id') }} as provider_instrument_id,
    provider_instrument_id::text as provider_instrument_id_raw,
    {{ blank_to_null('listing_id') }} as provider_listing_id,
    listing_id::text as provider_listing_id_raw,
    upper({{ blank_to_null('mic') }}) as venue_mic,
    mic::text as venue_mic_raw,
    {{ blank_to_null('local_symbol') }} as local_symbol,
    local_symbol::text as local_symbol_raw,
    upper({{ blank_to_null('trade_ccy') }}) as trading_currency_code,
    trade_ccy::text as trading_currency_raw,
    upper({{ blank_to_null('segment') }}) as market_segment,
    segment::text as market_segment_raw,
    upper({{ blank_to_null('listing_status') }}) as listing_status,
    listing_status::text as listing_status_raw,
    {{ safe_parse_timestamp("observed_at || 'T00:00:00Z'", 'iso_z') }} as source_observed_at,
    observed_at::text as source_observed_at_raw,
    md5(concat_ws('|', source_listing_record_id, provider_instrument_id, listing_id, mic, local_symbol, trade_ccy, segment, listing_status, observed_at)) as source_row_hash,
    'PROVIDER_A'::text as source_provider
from source
