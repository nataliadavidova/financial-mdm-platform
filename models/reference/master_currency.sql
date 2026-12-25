{{ config(materialized='table') }}

select
    md5('currency|' || upper(iso4217_code))::uuid as currency_id,
    upper(iso4217_code) as iso4217_code,
    numeric_code,
    currency_name,
    minor_unit,
    lower(currency_status) as currency_status,
    '2026-12-18T00:00:00Z'::timestamptz as created_at,
    '2026-12-18T00:00:00Z'::timestamptz as updated_at
from {{ ref('currency_reference') }}
