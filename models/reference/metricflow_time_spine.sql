{{ config(materialized='table') }}

-- Technical MetricFlow dependency only. This is a calendar spine, not an
-- observation timestamp and is not joined into any Phase 10 current-state metric.
select
    generate_series(
        date '2020-01-01',
        date '2035-12-31',
        interval '1 day'
    )::date as date_day
