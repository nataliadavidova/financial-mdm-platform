{{ config(materialized='view') }}

with matched_observations as (
    select
        decisions.preferred_candidate_instrument_id as instrument_id,
        observations.*
    from {{ ref('int_instrument_match_decisions') }} decisions
    join {{ ref('int_instrument_observations') }} observations
      on observations.source_system_code = decisions.source_system_code
     and observations.source_record_id = decisions.source_record_id
     and observations.provider_instrument_id = decisions.provider_instrument_id
    where decisions.match_status = 'matched'
), unpivoted as (
    select instrument_id, source_system_code, source_dataset, source_record_id,
           provider_instrument_id, source_row_hash, source_observed_at,
           canonical_instrument_type, is_stale,
           'isin'::text as attribute_name,
           isin_raw as source_raw_value,
           isin_normalized as normalized_value
    from matched_observations

    union all

    select instrument_id, source_system_code, source_dataset, source_record_id,
           provider_instrument_id, source_row_hash, source_observed_at,
           canonical_instrument_type, is_stale,
           'instrument_name'::text,
           instrument_name_raw,
           instrument_name
    from matched_observations

    union all

    select instrument_id, source_system_code, source_dataset, source_record_id,
           provider_instrument_id, source_row_hash, source_observed_at,
           canonical_instrument_type, is_stale,
           'instrument_type'::text,
           instrument_type_raw_value,
           canonical_instrument_type
    from matched_observations

    union all

    select instrument_id, source_system_code, source_dataset, source_record_id,
           provider_instrument_id, source_row_hash, source_observed_at,
           canonical_instrument_type, is_stale,
           'issue_currency_code'::text,
           issue_currency_raw,
           canonical_currency_code
    from matched_observations

    union all

    select instrument_id, source_system_code, source_dataset, source_record_id,
           provider_instrument_id, source_row_hash, source_observed_at,
           canonical_instrument_type, is_stale,
           'maturity_date'::text,
           maturity_date_raw,
           maturity_date::text
    from matched_observations

    union all

    select instrument_id, source_system_code, source_dataset, source_record_id,
           provider_instrument_id, source_row_hash, source_observed_at,
           canonical_instrument_type, is_stale,
           'instrument_status'::text,
           record_status_raw,
           case
               when record_status in ('ACTIVE', 'LIVE') then 'active'
               when record_status in ('INACTIVE', 'DELISTED', 'SUSPENDED') then 'inactive'
               else null
           end
    from matched_observations
), named as (
    select
        md5(
            instrument_id::text || '|' || attribute_name || '|' ||
            source_system_code || '|' || source_record_id || '|' || source_row_hash
        )::uuid as candidate_id,
        instrument_id,
        source_system_code,
        source_dataset,
        source_record_id,
        provider_instrument_id,
        source_row_hash,
        attribute_name,
        case source_system_code
            when 'PROVIDER_A' then case attribute_name
                when 'isin' then 'isin'
                when 'instrument_name' then 'security_name'
                when 'instrument_type' then 'security_type'
                when 'issue_currency_code' then 'issue_ccy'
                when 'maturity_date' then 'maturity_dt'
                when 'instrument_status' then 'record_status'
            end
            when 'PROVIDER_B' then case attribute_name
                when 'isin' then 'isin_code'
                when 'instrument_name' then 'name'
                when 'instrument_type' then 'asset_kind'
                when 'issue_currency_code' then 'denomination_currency'
                when 'maturity_date' then 'maturity_date'
                when 'instrument_status' then 'lifecycle'
            end
            when 'PROVIDER_C' then case attribute_name
                when 'isin' then 'global_id'
                when 'instrument_name' then 'display_label'
                when 'instrument_type' then 'kind'
                when 'issue_currency_code' then 'issue_currency'
                when 'maturity_date' then 'maturity'
                when 'instrument_status' then 'life_cycle'
            end
        end as source_attribute_name,
        source_raw_value,
        normalized_value,
        source_observed_at,
        canonical_instrument_type,
        is_stale
    from unpivoted
)
select *
from named
