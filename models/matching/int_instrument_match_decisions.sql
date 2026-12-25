{{ config(materialized='view') }}

with summaries as (
    select
        source_system_code,
        source_dataset,
        source_record_id,
        provider_instrument_id,
        max(isin_normalized) as isin_normalized,
        max(isin_status) as isin_status,
        max(instrument_name) as instrument_name,
        max(issuer_name) as issuer_name,
        max(canonical_instrument_type) as canonical_instrument_type,
        bool_or(mapping_conflict) as mapping_conflict,
        count(distinct candidate_instrument_id) as candidate_count,
        coalesce(
            array_agg(distinct candidate_instrument_id) filter (where candidate_instrument_id is not null),
            '{}'::uuid[]
        ) as candidate_instrument_ids,
        string_agg(distinct candidate_reason, ', ' order by candidate_reason) as candidate_reasons,
        (min(candidate_instrument_id::text) filter (where candidate_rank = 1 and candidate_instrument_id is not null))::uuid as preferred_candidate_instrument_id
    from {{ ref('int_instrument_match_candidates') }}
    group by source_system_code, source_dataset, source_record_id, provider_instrument_id
)
select
    summaries.*,
    case
        when mapping_conflict then 'unresolved'
        when preferred_candidate_instrument_id is not null
         and (candidate_reasons like '%confirmed_source_mapping%' or isin_status = 'valid')
            then 'matched'
        when candidate_count > 1 then 'ambiguous'
        else 'unresolved'
    end as match_status,
    case
        when mapping_conflict then 'confirmed_mapping_conflict'
        when candidate_reasons like '%confirmed_source_mapping%' then 'confirmed_source_mapping_reused'
        when isin_status = 'valid' and preferred_candidate_instrument_id is not null then 'isin_exact'
        when candidate_count > 1 then 'missing_isin_multiple_candidates'
        when isin_status in ('missing', 'invalid') then 'missing_or_invalid_isin_requires_review'
        when isin_status = 'valid' then 'valid_isin_no_registry'
        else 'no_deterministic_candidate'
    end as decision_reason,
    case
        when mapping_conflict then null::numeric(5, 4)
        when preferred_candidate_instrument_id is not null
         and (candidate_reasons like '%confirmed_source_mapping%' or isin_status = 'valid')
            then 1.0000::numeric(5, 4)
        else null::numeric(5, 4)
    end as match_confidence
from summaries
