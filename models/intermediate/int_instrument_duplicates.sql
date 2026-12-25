{{ config(materialized='view') }}

select *
from {{ ref('int_instrument_normalized') }}
where record_disposition = 'duplicate'
