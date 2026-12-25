{{ config(tags=['phase6']) }}

with fixture as (
    select *
    from (values
        ('PROVIDER_A'::text, 'A-001'::text, 'same timestamp'::text, 1::integer, 'hash-a'::text),
        ('PROVIDER_B'::text, 'B-001'::text, 'same timestamp'::text, 1::integer, 'hash-b'::text)
    ) as values(source_system_code, source_record_id, source_observed_at, priority_rank, source_row_hash)
), ranked as (
    select *, row_number() over (
        order by priority_rank, source_observed_at desc, source_record_id, source_row_hash
    ) as candidate_rank
    from fixture
)
select source_record_id, candidate_rank
from ranked
where candidate_rank = 1
  and source_record_id <> 'A-001'
