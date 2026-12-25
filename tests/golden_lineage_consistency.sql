{{ config(tags=['phase6']) }}

with expected as (
    select instrument_id, 'isin'::text as attribute_name, isin::text as expected_value
    from {{ ref('master_instrument') }}
    union all
    select instrument_id, 'instrument_name', instrument_name::text
    from {{ ref('master_instrument') }}
    union all
    select instrument_id, 'instrument_type', lower(instrument_type)::text
    from {{ ref('master_instrument') }}
    union all
    select instrument_id, 'instrument_status', lower(instrument_status)::text
    from {{ ref('master_instrument') }}
    where instrument_status is not null
    union all
    select m.instrument_id, 'issue_currency_code', c.iso4217_code::text
    from {{ ref('master_instrument') }} m
    join {{ ref('master_currency') }} c on c.currency_id = m.issue_currency_id
    union all
    select instrument_id, 'maturity_date', maturity_date::text
    from {{ ref('master_instrument') }}
    where maturity_date is not null
), selected as (
    select instrument_id, attribute_name, lower(normalized_value)::text as selected_value
    from {{ ref('attribute_lineage') }}
    where is_selected
)
select expected.instrument_id, expected.attribute_name, expected.expected_value, selected.selected_value
from expected
left join selected
  on selected.instrument_id = expected.instrument_id
 and selected.attribute_name = expected.attribute_name
where selected.instrument_id is null
   or selected.selected_value <> lower(expected.expected_value)
