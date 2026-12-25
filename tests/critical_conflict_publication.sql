{{ config(tags=['phase6']) }}

select c.instrument_id, c.attribute_name, m.publication_status
from {{ ref('int_attribute_conflicts') }} c
join {{ ref('master_instrument') }} m using (instrument_id)
where c.conflict_severity = 'critical'
  and m.publication_status <> 'publication_exception'
