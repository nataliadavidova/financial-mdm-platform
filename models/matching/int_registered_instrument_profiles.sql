{{ config(materialized='view') }}

select distinct
    registry.instrument_id,
    registry.isin,
    upper(regexp_replace(coalesce(observations.issuer_name, ''), '[^A-Z0-9]', '', 'g')) as issuer_match_key,
    observations.canonical_instrument_type,
    upper(regexp_replace(coalesce(observations.instrument_name, ''), '[^A-Z0-9]', '', 'g')) as instrument_name_match_key
from {{ ref('int_instrument_observations') }} observations
join {{ source('identity', 'instrument_identity_registry') }} registry
    on registry.isin = observations.isin_normalized
   and registry.identity_status = 'active'
where observations.isin_status = 'valid'
