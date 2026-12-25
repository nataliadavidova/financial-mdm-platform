{{ config(materialized='table') }}

select
    md5('source_system|' || upper(source_system_code))::uuid as source_system_id,
    upper(source_system_code) as source_system_code,
    source_system_name,
    description,
    is_active,
    '2026-12-18T00:00:00Z'::timestamptz as created_at,
    '2026-12-18T00:00:00Z'::timestamptz as updated_at
from {{ ref('source_system_reference') }}
