{{ config(materialized='view') }}

with source as (
    select * from {{ ref('provider_c_listings') }}
)
select
    'PROVIDER_C'::text as source_system_code,
    'provider_c_listings'::text as source_dataset,
    {{ blank_to_null('listing_key') }} as source_listing_id,
    listing_key::text as source_listing_id_raw,
    {{ blank_to_null('instrument_ref') }} as provider_instrument_id,
    instrument_ref::text as provider_instrument_id_raw,
    null::text as provider_listing_id,
    null::text as provider_listing_id_raw,
    upper({{ blank_to_null('venue_code') }}) as venue_mic,
    venue_code::text as venue_mic_raw,
    {{ blank_to_null('symbol') }} as local_symbol,
    symbol::text as local_symbol_raw,
    upper({{ blank_to_null('trading_currency') }}) as trading_currency_code,
    trading_currency::text as trading_currency_raw,
    upper({{ blank_to_null('market') }}) as market_segment,
    market::text as market_segment_raw,
    upper({{ blank_to_null('life_cycle') }}) as listing_status,
    life_cycle::text as listing_status_raw,
    {{ safe_parse_timestamp('as_of_epoch', 'epoch') }} as source_observed_at,
    as_of_epoch::text as source_observed_at_raw,
    md5(concat_ws('|', listing_key, instrument_ref, venue_code, symbol, trading_currency, market, life_cycle, as_of_epoch)) as source_row_hash,
    'PROVIDER_C'::text as source_provider
from source
