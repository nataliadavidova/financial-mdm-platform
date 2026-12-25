{% snapshot master_instrument_snapshot %}

{{
    config(
        target_schema=var('snapshot_target_schema', 'history'),
        unique_key='instrument_id',
        strategy='check',
        check_cols=[
            'issuer_id',
            'isin',
            'instrument_name',
            'instrument_type',
            'issue_currency_id',
            'maturity_date',
            'instrument_status',
            'publication_status',
            'publication_exception_reason'
        ],
        invalidate_hard_deletes=true
    )
}}

select
    instrument_id,
    issuer_id,
    isin,
    instrument_name,
    instrument_type,
    issue_currency_id,
    maturity_date,
    instrument_status,
    publication_status,
    publication_exception_reason
from {{ ref('master_instrument') }}

{% endsnapshot %}
