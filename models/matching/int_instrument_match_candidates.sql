{{ config(materialized='view') }}

with source_records as (
    select *
    from {{ ref('int_instrument_observations') }}
), registry_by_isin as (
    select instrument_id, isin
    from {{ source('identity', 'instrument_identity_registry') }}
    where identity_status = 'active'
), confirmed_mappings as (
    select
        mapping.source_system_code,
        mapping.source_instrument_id,
        mapping.instrument_id as confirmed_mapping_instrument_id,
        registry.isin as confirmed_mapping_isin,
        mapping.mapping_status
    from {{ source('identity', 'instrument_source_mapping') }} mapping
    join {{ source('identity', 'instrument_identity_registry') }} registry
        on registry.instrument_id = mapping.instrument_id
), profiles as (
    select * from {{ ref('int_registered_instrument_profiles') }}
), candidate_pairs_raw as (
    select
        source.source_system_code,
        source.source_dataset,
        source.source_record_id,
        source.provider_instrument_id,
        source.isin_normalized,
        source.isin_status,
        source.instrument_name,
        source.issuer_name,
        source.canonical_instrument_type,
        mappings.confirmed_mapping_instrument_id,
        mappings.confirmed_mapping_isin,
        case
            when mappings.confirmed_mapping_instrument_id is not null
             and source.isin_normalized is not null
             and source.isin_normalized <> mappings.confirmed_mapping_isin
                then true
            else false
        end as mapping_conflict,
        mappings.confirmed_mapping_instrument_id as candidate_instrument_id,
        case
            when mappings.confirmed_mapping_instrument_id is not null
                then 'confirmed_source_mapping'
            else null
        end as candidate_reason,
        1 as evidence_priority
    from source_records source
    left join confirmed_mappings mappings
        on mappings.source_system_code = source.source_system_code
       and mappings.source_instrument_id = source.provider_instrument_id
    where mappings.confirmed_mapping_instrument_id is not null

    union all

    select
        source.source_system_code,
        source.source_dataset,
        source.source_record_id,
        source.provider_instrument_id,
        source.isin_normalized,
        source.isin_status,
        source.instrument_name,
        source.issuer_name,
        source.canonical_instrument_type,
        mappings.confirmed_mapping_instrument_id,
        mappings.confirmed_mapping_isin,
        case
            when mappings.confirmed_mapping_instrument_id is not null
             and source.isin_normalized is not null
             and source.isin_normalized <> mappings.confirmed_mapping_isin
                then true
            else false
        end as mapping_conflict,
        registry.instrument_id as candidate_instrument_id,
        'isin_exact_registry' as candidate_reason,
        2 as evidence_priority
    from source_records source
    join registry_by_isin registry
        on registry.isin = source.isin_normalized
    left join confirmed_mappings mappings
        on mappings.source_system_code = source.source_system_code
       and mappings.source_instrument_id = source.provider_instrument_id
    where source.isin_status = 'valid'

    union all

    select
        source.source_system_code,
        source.source_dataset,
        source.source_record_id,
        source.provider_instrument_id,
        source.isin_normalized,
        source.isin_status,
        source.instrument_name,
        source.issuer_name,
        source.canonical_instrument_type,
        mappings.confirmed_mapping_instrument_id,
        mappings.confirmed_mapping_isin,
        false as mapping_conflict,
        profiles.instrument_id as candidate_instrument_id,
        'same_issuer_missing_isin' as candidate_reason,
        3 as evidence_priority
    from source_records source
    join profiles
        on profiles.issuer_match_key = upper(regexp_replace(coalesce(source.issuer_name, ''), '[^A-Z0-9]', '', 'g'))
       and profiles.canonical_instrument_type = source.canonical_instrument_type
    left join confirmed_mappings mappings
        on mappings.source_system_code = source.source_system_code
       and mappings.source_instrument_id = source.provider_instrument_id
    where source.isin_status <> 'valid'
      and mappings.confirmed_mapping_instrument_id is null
), candidate_pairs as (
    select distinct on (
        source_system_code,
        source_record_id,
        provider_instrument_id,
        candidate_instrument_id
    )
        candidate_pairs_raw.*
    from candidate_pairs_raw
    where candidate_instrument_id is not null
    order by
        source_system_code,
        source_record_id,
        provider_instrument_id,
        candidate_instrument_id,
        evidence_priority
), no_candidate_rows as (
    select
        source.source_system_code,
        source.source_dataset,
        source.source_record_id,
        source.provider_instrument_id,
        source.isin_normalized,
        source.isin_status,
        source.instrument_name,
        source.issuer_name,
        source.canonical_instrument_type,
        mappings.confirmed_mapping_instrument_id,
        mappings.confirmed_mapping_isin,
        case
            when mappings.confirmed_mapping_instrument_id is not null
             and source.isin_normalized is not null
             and source.isin_normalized <> mappings.confirmed_mapping_isin
                then true
            else false
        end as mapping_conflict,
        null::uuid as candidate_instrument_id,
        case
            when mappings.confirmed_mapping_instrument_id is not null
                then 'confirmed_mapping_conflict'
            when source.isin_status = 'valid'
                then 'valid_isin_no_registry'
            else 'no_deterministic_candidate'
        end as candidate_reason,
        99 as evidence_priority
    from source_records source
    left join confirmed_mappings mappings
        on mappings.source_system_code = source.source_system_code
       and mappings.source_instrument_id = source.provider_instrument_id
    where not exists (
        select 1
        from candidate_pairs candidates
        where candidates.source_system_code = source.source_system_code
          and candidates.source_record_id = source.source_record_id
          and candidates.provider_instrument_id is not distinct from source.provider_instrument_id
    )
)
select
    candidates.*,
    count(candidates.candidate_instrument_id) over (
        partition by candidates.source_system_code, candidates.source_record_id, candidates.provider_instrument_id
    ) as candidate_count,
    row_number() over (
        partition by candidates.source_system_code, candidates.source_record_id, candidates.provider_instrument_id
        order by candidates.evidence_priority, candidates.candidate_instrument_id
    ) as candidate_rank
from (
    select * from candidate_pairs
    union all
    select * from no_candidate_rows
) candidates
