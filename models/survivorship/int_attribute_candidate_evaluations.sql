{{ config(materialized='view') }}

with parameters as (
    select max(config_value)::timestamptz as reference_timestamp
    from {{ ref('normalization_config') }}
    where config_key = 'reference_timestamp'
), candidates as (
    select
        candidates.*,
        rules.priority_rank,
        rules.freshness_days,
        rules.is_critical,
        rules.nulls_allowed,
        rules.validity_rule,
        rules.rule_note,
        parameters.reference_timestamp,
        case
            when candidates.attribute_name = 'maturity_date'
             and candidates.canonical_instrument_type <> 'BOND'
                then false
            when candidates.normalized_value is null
              or btrim(candidates.normalized_value) = ''
                then false
            when rules.validity_rule = 'valid_isin'
                then length(candidates.normalized_value) = 12
                 and candidates.normalized_value ~ '^[A-Z0-9]{12}$'
                 and candidates.normalized_value = registry.isin
            when rules.validity_rule = 'non_blank_text'
                then true
            when rules.validity_rule = 'equity_or_bond'
                then candidates.normalized_value in ('EQUITY', 'BOND')
            when rules.validity_rule = 'fiat_currency'
                then currencies.currency_id is not null
            when rules.validity_rule = 'bond_date'
                then candidates.normalized_value ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
            when rules.validity_rule = 'known_status'
                then candidates.normalized_value in ('active', 'inactive')
            else false
        end as value_is_valid,
        candidates.source_observed_at is not null
        and candidates.source_observed_at >= parameters.reference_timestamp
            - (rules.freshness_days * interval '1 day') as value_is_fresh
    from {{ ref('int_matched_attribute_candidates') }} candidates
    join {{ ref('attribute_source_priority') }} rules
      on rules.entity_type = 'instrument'
     and rules.attribute_name = candidates.attribute_name
     and rules.source_system_code = candidates.source_system_code
     and rules.is_active
    cross join parameters
    left join {{ source('identity', 'instrument_identity_registry') }} registry
      on registry.instrument_id = candidates.instrument_id
    left join {{ ref('master_currency') }} currencies
      on currencies.iso4217_code = candidates.normalized_value
), classified as (
    select
        candidates.*,
        case
            when candidates.attribute_name = 'maturity_date'
             and candidates.canonical_instrument_type <> 'BOND'
                then true
            when candidates.normalized_value is null
              or btrim(candidates.normalized_value) = ''
                then false
            when not candidates.value_is_valid then false
            when not candidates.value_is_fresh then false
            else true
        end as is_eligible,
        case
            when candidates.attribute_name = 'maturity_date'
             and candidates.canonical_instrument_type <> 'BOND'
                then 'not_applicable_to_equity'
            when candidates.normalized_value is null
              or btrim(candidates.normalized_value) = ''
                then 'null_or_blank_value'
            when not candidates.value_is_valid then 'invalid_value'
            when not candidates.value_is_fresh then 'stale_value'
            else null
        end as rejection_reason
    from candidates
)
select *
from classified
