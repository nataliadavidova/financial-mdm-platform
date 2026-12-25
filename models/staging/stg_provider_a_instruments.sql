{{ config(materialized='view') }}

with source as (
    select * from {{ ref('provider_a_instruments') }}
), prepared as (
    select
        'PROVIDER_A'::text as source_system_code,
        'provider_a_instruments'::text as source_dataset,
        {{ blank_to_null('source_record_id') }} as source_record_id,
        source_record_id::text as source_record_id_raw,
        {{ blank_to_null('provider_instrument_id') }} as provider_instrument_id,
        provider_instrument_id::text as provider_instrument_id_raw,
        {{ blank_to_null('security_name') }} as instrument_name,
        security_name::text as instrument_name_raw,
        upper({{ blank_to_null('security_type') }}) as instrument_type_raw,
        security_type::text as instrument_type_raw_value,
        {{ normalize_isin('isin') }} as isin_normalized,
        isin::text as isin_raw,
        {{ blank_to_null('issuer_name') }} as issuer_name,
        issuer_name::text as issuer_name_raw,
        upper({{ blank_to_null('issue_ccy') }}) as issue_currency_code,
        issue_ccy::text as issue_currency_raw,
        {{ safe_parse_date('maturity_dt', 'iso') }} as maturity_date,
        maturity_dt::text as maturity_date_raw,
        upper({{ blank_to_null('provider_classification') }}) as classification_raw,
        provider_classification::text as classification_raw_value,
        upper({{ blank_to_null('record_status') }}) as record_status,
        record_status::text as record_status_raw,
        {{ safe_parse_timestamp('source_updated_at', 'iso_z') }} as source_observed_at,
        source_updated_at::text as source_observed_at_raw,
        md5(concat_ws('|', source_record_id, provider_instrument_id, security_name, security_type, isin, issuer_name, issue_ccy, maturity_dt, provider_classification, record_status, source_updated_at)) as source_row_hash
    from source
)
select
    prepared.*,
    case
        when isin_normalized is null then 'missing'
        when {{ isin_is_valid('isin_normalized') }} then 'valid'
        else 'invalid'
    end as isin_status,
    'PROVIDER_A'::text as source_provider
from prepared
