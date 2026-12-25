{{ config(materialized='view') }}

select *
from {{ ref('int_attribute_candidate_evaluations') }}
where is_eligible
