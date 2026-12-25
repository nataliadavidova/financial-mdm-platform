{{ config(materialized='view') }}

with source as (
    select * from {{ ref('provider_b_listings') }}
)
select
    'PROVIDER_B'::text as source_system_code,
    'provider_b_listings'::text as source_dataset,
    {{ blank_to_null('listing_record_key') }} as source_listing_id,
    listing_record_key::text as source_listing_id_raw,
    {{ blank_to_null('instrument_code') }} as provider_instrument_id,
    instrument_code::text as provider_instrument_id_raw,
    null::text as provider_listing_id,
    null::text as provider_listing_id_raw,
    upper({{ blank_to_null('exchange_code') }}) as venue_mic,
    exchange_code::text as venue_mic_raw,
    {{ blank_to_null('ticker') }} as local_symbol,
    ticker::text as local_symbol_raw,
    upper({{ blank_to_null('quote_currency') }}) as trading_currency_code,
    quote_currency::text as trading_currency_raw,
    upper({{ blank_to_null('market_segment') }}) as market_segment,
    market_segment::text as market_segment_raw,
    upper({{ blank_to_null('status') }}) as listing_status,
    status::text as listing_status_raw,
    {{ safe_parse_timestamp('observed_timestamp', 'slash_offset') }} as source_observed_at,
    observed_timestamp::text as source_observed_at_raw,
    md5(concat_ws('|', listing_record_key, instrument_code, exchange_code, ticker, quote_currency, market_segment, status, observed_timestamp)) as source_row_hash,
    'PROVIDER_B'::text as source_provider
from source
