{{ config(materialized='table') }}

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
    created_at,
    updated_at
from {{ ref('master_instrument') }}
where publication_status = 'published'
