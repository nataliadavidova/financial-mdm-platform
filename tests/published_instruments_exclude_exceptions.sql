{{ config(tags=['phase7']) }}

select p.instrument_id
from {{ ref('published_instruments') }} p
join {{ ref('master_instrument') }} m using (instrument_id)
where p.publication_status <> 'published'
   or m.publication_status <> 'published'
   or m.instrument_id in (
       select instrument_id
       from {{ ref('instrument_publication_exceptions') }}
   )
