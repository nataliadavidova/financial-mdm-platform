{{ config(tags=['phase6']) }}

select instrument_id, attribute_name, count(*) as selected_count
from {{ ref('attribute_lineage') }}
where is_selected
group by instrument_id, attribute_name
having count(*) <> 1
