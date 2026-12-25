{{ config(tags=['phase6']) }}

with checks as (
    select exists (
        select 1
        from {{ ref('master_instrument') }} m
        where m.isin = 'ZZ0000000016'
          and m.instrument_name = 'Northstar Energy plc'
    ) as northstar_priority_ok
    , exists (
        select 1
        from {{ ref('master_instrument') }} m
        join {{ ref('master_currency') }} c on c.currency_id = m.issue_currency_id
        where m.isin = 'ZZ0000000271'
          and c.iso4217_code = 'EUR'
          and exists (
              select 1
              from {{ ref('attribute_lineage') }} l
              where l.instrument_id = m.instrument_id
                and l.attribute_name = 'issue_currency_code'
                and l.is_selected
                and l.source_system_code = 'PROVIDER_B'
          )
    ) as coastal_null_fallback_ok
    , exists (
        select 1
        from {{ ref('master_instrument') }} m
        join {{ source('identity', 'instrument_identity_registry') }} r using (instrument_id)
        where r.isin = 'ZZ0000000107'
          and m.publication_status = 'publication_exception'
          and m.issue_currency_id is null
          and m.publication_exception_reason like '%issue_currency_code: critical_conflict%'
    ) as juniper_conflict_ok
    , not exists (
        select 1
        from {{ ref('attribute_lineage') }} l
        join {{ source('identity', 'instrument_identity_registry') }} r using (instrument_id)
        where r.isin = 'ZZ0000000123'
          and l.attribute_name = 'instrument_status'
          and l.is_selected
          and l.source_system_code = 'PROVIDER_B'
    ) as stale_provider_excluded_ok
)
select 'phase6_expected_scenario_failed' as failure
from checks
where not (northstar_priority_ok and coastal_null_fallback_ok and juniper_conflict_ok and stale_provider_excluded_ok)
