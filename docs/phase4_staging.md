# Phase 4 — Staging, Standardization and Normalization

## Scope and boundary

Phase 4 consumes the nine Phase 3 dbt seeds through `ref()` and creates only source-specific staging views and provider-level intermediate views. It does not merge provider records, populate the identity registry, create canonical entities, select survivorship winners across providers, or model history/incremental processing.

## Staging models

All six staging models are views in the `analytics` schema. Each staging row corresponds to exactly one raw CSV input row. Raw values needed for provenance are retained in `*_raw` columns, while normalized columns provide consistent names and safe conversions.

| Model | Grain | Raw dependency |
|---|---|---|
| `stg_provider_a_instruments` | One Provider A instrument source row | `ref('provider_a_instruments')` |
| `stg_provider_b_instruments` | One Provider B instrument source row | `ref('provider_b_instruments')` |
| `stg_provider_c_instruments` | One Provider C instrument source row | `ref('provider_c_instruments')` |
| `stg_provider_a_listings` | One Provider A listing source row | `ref('provider_a_listings')` |
| `stg_provider_b_listings` | One Provider B listing source row | `ref('provider_b_listings')` |
| `stg_provider_c_listings` | One Provider C listing source row | `ref('provider_c_listings')` |

Common staging concepts include `source_system_code`, `source_dataset`, source-row/listing IDs, provider instrument IDs, normalized names/codes, `source_row_hash`, raw source values, parsed `source_observed_at`, and source status/classification values. External identifiers remain opaque text and retain leading zeros.

## Reusable macros

- `blank_to_null`: trims text and converts blank strings to SQL NULL.
- `normalize_isin`: uppercases and removes formatting characters while retaining the raw value separately.
- `isin_is_valid`: checks normalized ISIN shape and the Luhn/check digit.
- `safe_parse_date`: parses the two provider date layouts and returns NULL for unsafe formats.
- `safe_parse_timestamp`: safely parses ISO-Z, slash/offset, and epoch timestamp layouts.

The macros are used across repeated provider transformations. Provider-specific field selection remains in the staging models rather than being hidden behind a generic abstraction.

## Configuration seeds

- `raw.classification_mappings` maps provider classification vocabularies to `EQUITY` or `BOND`.
- `raw.currency_mappings` maps provider currency codes to canonical fiat currency codes.
- `raw.normalization_config` fixes the Phase 4 reference timestamp at `2026-12-18T00:00:00Z` and the stale threshold at 180 days.

The fixed configuration makes stale flags reproducible and avoids using the wall clock during builds.

## Intermediate models and dispositions

Instrument and listing streams are combined with `UNION ALL`, retaining `source_system_code` and provider-level identifiers. A deterministic duplicate group is formed per source using the provider instrument/listing identifier, or a source-row fallback when that identifier is missing. The newest source observation wins; exact ties are stable because tied rows have identical raw hashes in the deliberate duplicate scenarios.

Each input row receives exactly one disposition in the accounting models:

- `accepted`: the winning row has the required provider-level identifier and a mapped classification/currency.
- `duplicate`: a non-winning row in a provider-level duplicate group; it remains queryable.
- `quarantined`: the winning row is unusable for normalized output, currently because of a missing external instrument identifier or unmapped classification/trading currency.

Missing or invalid ISINs and stale timestamps are preserved as flags on accepted observations because they remain useful for later entity resolution and DQ. They are not silently discarded.

| Model family | Purpose |
|---|---|
| `int_instrument_normalized` | Unioned instrument stream with mappings, stale/ISIN flags, duplicate rank, and disposition |
| `int_instrument_observations` | Accepted, deduplicated instrument observations |
| `int_instrument_duplicates` | Duplicate instrument rows not selected as winners |
| `int_instrument_quarantine` | Unusable instrument winners with reasons |
| `int_instrument_record_accounting` | One accounting row per instrument input row |
| `int_listing_normalized` | Unioned listing stream with currency mapping, duplicate rank, and disposition |
| `int_listing_observations` | Accepted, deduplicated listing observations |
| `int_listing_duplicates` | Duplicate listing rows, if introduced later |
| `int_listing_quarantine` | Unusable listing winners with reasons |
| `int_listing_record_accounting` | One accounting row per listing input row |

## Data quality and regression tests

The YAML tests check required structural fields and allowed dispositions without asserting that deliberately imperfect source fields are complete. Singular tests enforce accepted provider-level uniqueness, accounting row-count reconciliation, accepted-output invariants, and the independent Phase 3 scenario expectations.

The scenario regression test checks that overlap, multiple listings, conflicting names, missing/invalid ISINs, duplicates, stale observations, ambiguous no-ISIN candidates, missing identifiers, unmapped classifications, and leading-zero identifiers remain observable. These expected source anomalies pass as data, while transformation regressions fail the build.

## Current limitations

- There is no cross-provider identity resolution or canonical instrument creation.
- Provider-level deduplication is deterministic but not semantic entity matching.
- Invalid/missing ISINs are flagged, not repaired.
- The quarantine policy is intentionally small and may expand when source contracts become more detailed.
- Listing observations are normalized but no listing crosswalk or venue mastering exists.
