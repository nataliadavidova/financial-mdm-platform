{{ config(tags=['phase9']) }}

with current_snapshot as (
    select distinct on (instrument_id)
        instrument_id,
        issuer_id,
        isin,
        instrument_name,
        instrument_type,
        issue_currency_id,
        maturity_date,
        instrument_status,
        publication_status,
        publication_exception_reason
    from {{ ref('master_instrument_snapshot') }}
    where dbt_valid_to is null
    order by instrument_id, dbt_valid_from desc, dbt_scd_id desc
), authoritative as (
    select
        instrument_id,
        issuer_id,
        isin,
        instrument_name,
        instrument_type,
        issue_currency_id,
        maturity_date,
        instrument_status,
        publication_status,
        publication_exception_reason
    from {{ ref('master_instrument') }}
)
select coalesce(current_snapshot.instrument_id, authoritative.instrument_id) as instrument_id
from current_snapshot
full outer join authoritative using (instrument_id)
where current_snapshot.instrument_id is null
   or authoritative.instrument_id is null
   or current_snapshot.issuer_id is distinct from authoritative.issuer_id
   or current_snapshot.isin is distinct from authoritative.isin
   or current_snapshot.instrument_name is distinct from authoritative.instrument_name
   or current_snapshot.instrument_type is distinct from authoritative.instrument_type
   or current_snapshot.issue_currency_id is distinct from authoritative.issue_currency_id
   or current_snapshot.maturity_date is distinct from authoritative.maturity_date
   or current_snapshot.instrument_status is distinct from authoritative.instrument_status
   or current_snapshot.publication_status is distinct from authoritative.publication_status
   or current_snapshot.publication_exception_reason is distinct from authoritative.publication_exception_reason
