{{ config(materialized='table') }}

with parameters as (
    select max(config_value)::timestamptz as reference_timestamp
    from {{ ref('normalization_config') }}
    where config_key = 'reference_timestamp'
), selections as (
    select *
    from {{ ref('int_winning_attribute_values') }}
), exceptions as (
    select
        instrument_id,
        string_agg(attribute_name || ': ' || selection_status, '; ' order by attribute_name) as exception_reason
    from selections
    where selection_status = 'critical_conflict'
       or (
            selection_status = 'no_eligible_candidate'
            and attribute_name in ('instrument_name', 'instrument_type', 'instrument_status', 'maturity_date')
       )
    group by instrument_id
), pivoted as (
    select
        instrument_id,
        max(selected_normalized_value) filter (where attribute_name = 'instrument_name') as instrument_name,
        max(selected_normalized_value) filter (where attribute_name = 'instrument_type') as instrument_type,
        max(selected_normalized_value) filter (where attribute_name = 'issue_currency_code') as issue_currency_code,
        max(selected_normalized_value) filter (where attribute_name = 'maturity_date') as maturity_date_text,
        max(selected_normalized_value) filter (where attribute_name = 'instrument_status') as instrument_status
    from selections
    group by instrument_id
), registry as (
    select instrument_id, isin
    from {{ source('identity', 'instrument_identity_registry') }}
    where identity_status = 'active'
)
select
    registry.instrument_id,
    null::uuid as issuer_id,
    registry.isin,
    pivoted.instrument_name,
    lower(pivoted.instrument_type) as instrument_type,
    currencies.currency_id as issue_currency_id,
    case when pivoted.maturity_date_text is not null then pivoted.maturity_date_text::date end as maturity_date,
    pivoted.instrument_status,
    case when exceptions.instrument_id is null then 'published' else 'publication_exception' end as publication_status,
    exceptions.exception_reason as publication_exception_reason,
    parameters.reference_timestamp as created_at,
    parameters.reference_timestamp as updated_at
from registry
join pivoted using (instrument_id)
left join {{ ref('master_currency') }} currencies
  on currencies.iso4217_code = pivoted.issue_currency_code
cross join parameters
left join exceptions using (instrument_id)
