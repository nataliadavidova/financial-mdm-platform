with scenario_checks as (
    select
        'OVERLAP_NORTHSTAR_ENERGY' as scenario_id,
        (select count(distinct source_system_code)
         from {{ ref('int_instrument_normalized') }}
         where isin_normalized = 'ZZ0000000016') >= 3 as observed
    union all
    select
        'MULTIPLE_LISTINGS_NORTHSTAR',
        (select count(*) from {{ ref('int_listing_normalized') }}
         where source_system_code = 'PROVIDER_A'
           and provider_instrument_id = 'A-EQ-0001') >= 2
    union all
    select
        'CONFLICTING_NAMES',
        (select count(*) from {{ ref('stg_provider_a_instruments') }} where source_record_id = '000001' and instrument_name = 'Northstar Energy plc') = 1
        and (select count(*) from {{ ref('stg_provider_b_instruments') }} where source_record_id = 'B-000001' and instrument_name = 'North Star Energy PLC') = 1
        and (select count(*) from {{ ref('stg_provider_c_instruments') }} where source_record_id = 'C-000001' and instrument_name = 'Northstar Energy Holdings') = 1
    union all
    select
        'MISSING_ISIN',
        (select count(*) from {{ ref('int_instrument_normalized') }} where isin_status = 'missing') >= 5
    union all
    select
        'INVALID_ISIN',
        (select count(*) from {{ ref('int_instrument_normalized') }} where isin_status = 'invalid') >= 2
    union all
    select
        'DUPLICATE_SOURCE_RECORD',
        (select count(*) from {{ ref('int_instrument_duplicates') }} where source_system_code in ('PROVIDER_A', 'PROVIDER_C')) = 2
    union all
    select
        'STALE_RECORDS',
        (select count(*) from {{ ref('int_instrument_normalized') }} where is_stale) >= 2
    union all
    select
        'AMBIGUOUS_NO_ISIN_CANDIDATES',
        (select count(*) from {{ ref('int_instrument_normalized') }}
         where source_system_code = 'PROVIDER_B'
           and source_record_id in ('B-000021', 'B-000022')
           and instrument_name = 'Union Rail Holdings Common'
           and isin_status = 'missing') = 2
    union all
    select
        'MISSING_EXTERNAL_INSTRUMENT_IDENTIFIER',
        (select count(*) from {{ ref('int_instrument_quarantine') }}
         where quarantine_reason = 'missing_external_instrument_id'
           and source_record_id in ('B-000022', 'C-000022')) = 2
    union all
    select
        'UNMAPPED_CLASSIFICATION',
        (select count(*) from {{ ref('int_instrument_quarantine') }}
         where quarantine_reason = 'unmapped_classification') = 3
    union all
    select
        'LEADING_ZERO_IDENTIFIERS',
        (select count(*) from {{ ref('stg_provider_b_instruments') }} where provider_instrument_id = '00000002') = 1
        and (select count(*) from {{ ref('stg_provider_c_instruments') }} where provider_instrument_id = '00000002') = 1
)
select scenario_id
from scenario_checks
where not observed
