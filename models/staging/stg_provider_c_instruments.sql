{{ config(materialized='view') }}

with source as (
    select * from {{ ref('provider_c_instruments') }}
), prepared as (
    select
        'PROVIDER_C'::text as source_system_code,
        'provider_c_instruments'::text as source_dataset,
        {{ blank_to_null('row_key') }} as source_record_id,
        row_key::text as source_record_id_raw,
        {{ blank_to_null('instrument_ref') }} as provider_instrument_id,
        instrument_ref::text as provider_instrument_id_raw,
        {{ blank_to_null('display_label') }} as instrument_name,
        display_label::text as instrument_name_raw,
        upper({{ blank_to_null('kind') }}) as instrument_type_raw,
        kind::text as instrument_type_raw_value,
        {{ normalize_isin('global_id') }} as isin_normalized,
        global_id::text as isin_raw,
        {{ blank_to_null('issuer_label') }} as issuer_name,
        issuer_label::text as issuer_name_raw,
        upper({{ blank_to_null('issue_currency') }}) as issue_currency_code,
        issue_currency::text as issue_currency_raw,
        {{ safe_parse_date('maturity', 'iso') }} as maturity_date,
        maturity::text as maturity_date_raw,
        upper({{ blank_to_null('category') }}) as classification_raw,
        category::text as classification_raw_value,
        upper({{ blank_to_null('life_cycle') }}) as record_status,
        life_cycle::text as record_status_raw,
        {{ safe_parse_timestamp('modified_at_epoch', 'epoch') }} as source_observed_at,
        modified_at_epoch::text as source_observed_at_raw,
        md5(concat_ws('|', row_key, instrument_ref, display_label, kind, global_id, issuer_label, issue_currency, maturity, category, life_cycle, modified_at_epoch)) as source_row_hash
    from source
)
select
    prepared.*,
    case
        when isin_normalized is null then 'missing'
        when {{ isin_is_valid('isin_normalized') }} then 'valid'
        else 'invalid'
    end as isin_status,
    'PROVIDER_C'::text as source_provider
from prepared
