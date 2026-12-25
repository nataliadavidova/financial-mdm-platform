{{ config(materialized='view') }}

select
    instrument_id,
    attribute_name,
    max(is_critical::integer)::boolean as is_critical,
    count(distinct normalized_value) as distinct_eligible_values,
    string_agg(distinct normalized_value, ' | ' order by normalized_value) as eligible_values,
    case when max(is_critical::integer) = 1 then 'critical' else 'non_critical' end as conflict_severity,
    case when max(is_critical::integer) = 1
        then 'Multiple valid eligible values; publication is blocked for this instrument.'
        else 'Multiple valid eligible values; configured priority and deterministic tie-break select one.'
    end as conflict_reason
from {{ ref('int_eligible_attribute_candidates') }}
group by instrument_id, attribute_name
having count(distinct normalized_value) > 1
