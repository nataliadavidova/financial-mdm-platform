{{ config(tags=['phase7']) }}

select 'published_boundary_count_mismatch' as failure
where (
    select count(*)
    from {{ ref('published_instruments') }}
) <> (
    select count(*)
    from {{ ref('master_instrument') }}
    where publication_status = 'published'
)
