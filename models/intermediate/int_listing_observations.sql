{{ config(materialized='view') }}

select *
from {{ ref('int_listing_normalized') }}
where record_disposition = 'accepted'
  and duplicate_rank = 1
