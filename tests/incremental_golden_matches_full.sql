{{ config(tags=['phase8']) }}

select
    coalesce(incremental.instrument_id, full_rebuild.instrument_id) as instrument_id,
    incremental.instrument_name as incremental_name,
    full_rebuild.instrument_name as full_rebuild_name,
    incremental.publication_status as incremental_publication_status,
    full_rebuild.publication_status as full_rebuild_publication_status
from {{ ref('master_instrument_incremental') }} incremental
full outer join {{ ref('master_instrument') }} full_rebuild using (instrument_id)
where incremental.instrument_id is null
   or full_rebuild.instrument_id is null
   or incremental.issuer_id is distinct from full_rebuild.issuer_id
   or incremental.isin is distinct from full_rebuild.isin
   or incremental.instrument_name is distinct from full_rebuild.instrument_name
   or incremental.instrument_type is distinct from full_rebuild.instrument_type
   or incremental.issue_currency_id is distinct from full_rebuild.issue_currency_id
   or incremental.maturity_date is distinct from full_rebuild.maturity_date
   or incremental.instrument_status is distinct from full_rebuild.instrument_status
   or incremental.publication_status is distinct from full_rebuild.publication_status
   or incremental.publication_exception_reason is distinct from full_rebuild.publication_exception_reason
