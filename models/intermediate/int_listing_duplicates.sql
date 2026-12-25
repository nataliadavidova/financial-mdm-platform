{{ config(materialized='view') }}

select *
from {{ ref('int_listing_normalized') }}
where record_disposition = 'duplicate'
