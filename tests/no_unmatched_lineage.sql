{{ config(tags=['phase6']) }}

select l.instrument_id, l.source_system_code, l.source_record_id, d.match_status
from {{ ref('attribute_lineage') }} l
join {{ ref('int_instrument_match_decisions') }} d
  on d.source_system_code = l.source_system_code
 and d.source_record_id = l.source_record_id
where d.match_status <> 'matched'
