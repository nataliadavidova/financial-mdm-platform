{{ config(materialized='table') }}

select
    md5(
        'attribute_priority|'
        || rules.entity_type || '|'
        || rules.attribute_name || '|'
        || upper(rules.source_system_code)
    )::uuid as attribute_source_priority_id,
    rules.entity_type,
    rules.attribute_name,
    source_system.source_system_id,
    upper(rules.source_system_code) as source_system_code,
    rules.priority_rank,
    rules.freshness_days,
    rules.is_critical,
    rules.nulls_allowed,
    rules.validity_rule,
    rules.rule_note,
    true as is_active,
    '2026-12-18T00:00:00Z'::timestamptz as created_at,
    '2026-12-18T00:00:00Z'::timestamptz as updated_at
from {{ ref('survivorship_priority_rules') }} rules
join {{ ref('source_system') }} source_system
  on source_system.source_system_code = upper(rules.source_system_code)
