{{ config(
    materialized='incremental',
    unique_key='instrument_id',
    incremental_strategy='delete+insert',
    on_schema_change='fail',
    tags=['phase8'],
    post_hook=[
        "delete from {{ this }} target where not exists (select 1 from {{ ref('master_instrument') }} current where current.instrument_id = target.instrument_id)"
    ]
) }}

/*
   Parallel demonstration model. Survivorship itself is still calculated by
   the validated full-rebuild graph in master_instrument. Only affected rows
   are upserted here, and each affected row therefore reflects all current
   eligible source candidates, not just the changed observation.
*/
with current_golden as (
    select
        master.instrument_id,
        master.issuer_id,
        master.isin,
        master.instrument_name,
        master.instrument_type,
        master.issue_currency_id,
        master.maturity_date,
        master.instrument_status,
        master.publication_status,
        master.publication_exception_reason,
        master.created_at,
        master.updated_at,
        fingerprints.input_fingerprint
    from {{ ref('master_instrument') }} master
    join {{ ref('int_incremental_instrument_change_fingerprints') }} fingerprints
      on fingerprints.instrument_id = master.instrument_id
),
{% if is_incremental() %}
prior_golden as (
    select *
    from {{ this }}
), affected as (
    select current.instrument_id
    from current_golden current
    left join prior_golden prior using (instrument_id)
    where prior.instrument_id is null
       or prior.input_fingerprint is distinct from current.input_fingerprint
    union
    select prior.instrument_id
    from prior_golden prior
    left join current_golden current using (instrument_id)
    where current.instrument_id is null
), rows_to_upsert as (
    select current.*
    from current_golden current
    join affected using (instrument_id)
)
{% else %}
rows_to_upsert as (
    select *
    from current_golden
)
{% endif %}
select *
from rows_to_upsert
