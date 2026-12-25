{{ config(materialized='view') }}

select
    source_system_code,
    source_dataset,
    source_listing_id,
    provider_instrument_id,
    source_row_hash,
    duplicate_group_key,
    duplicate_count,
    duplicate_rank,
    quarantine_reason,
    record_disposition
from {{ ref('int_listing_normalized') }}
