{{ config(materialized='view') }}

with source as (
    select * from {{ ref('provider_b_instruments') }}
), prepared as (
    select
        'PROVIDER_B'::text as source_system_code,
        'provider_b_instruments'::text as source_dataset,
        {{ blank_to_null('provider_record_key') }} as source_record_id,
        provider_record_key::text as source_record_id_raw,
        {{ blank_to_null('instrument_code') }} as provider_instrument_id,
        instrument_code::text as provider_instrument_id_raw,
        {{ blank_to_null('name') }} as instrument_name,
        name::text as instrument_name_raw,
        upper({{ blank_to_null('asset_kind') }}) as instrument_type_raw,
        asset_kind::text as instrument_type_raw_value,
        {{ normalize_isin('isin_code') }} as isin_normalized,
        isin_code::text as isin_raw,
        {{ blank_to_null('issuer') }} as issuer_name,
        issuer::text as issuer_name_raw,
        upper({{ blank_to_null('denomination_currency') }}) as issue_currency_code,
        denomination_currency::text as issue_currency_raw,
        {{ safe_parse_date('maturity_date', 'slash') }} as maturity_date,
        maturity_date::text as maturity_date_raw,
        upper({{ blank_to_null('class_code') }}) as classification_raw,
        class_code::text as classification_raw_value,
        upper({{ blank_to_null('lifecycle') }}) as record_status,
        lifecycle::text as record_status_raw,
        {{ safe_parse_timestamp('last_refresh', 'slash_offset') }} as source_observed_at,
        last_refresh::text as source_observed_at_raw,
        md5(concat_ws('|', provider_record_key, instrument_code, name, asset_kind, isin_code, issuer, denomination_currency, maturity_date, class_code, lifecycle, last_refresh)) as source_row_hash
    from source
)
select
    prepared.*,
    case
        when isin_normalized is null then 'missing'
        when {{ isin_is_valid('isin_normalized') }} then 'valid'
        else 'invalid'
    end as isin_status,
    'PROVIDER_B'::text as source_provider
from prepared
