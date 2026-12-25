# Phase 3 — Synthetic Provider Data and Raw Layer

## Scope

Phase 3 introduces only reproducible synthetic provider observations and dbt seed loading into PostgreSQL. It does not implement staging transformations, matching, identity-registry population, survivorship, golden records, or incremental processing.

The generator creates a 36-instrument synthetic universe: 24 equities and 12 bonds. Provider coverage overlaps but is intentionally not identical. Provider identifiers are explicitly instrument-level. Listing rows use separate provider listing identifiers and refer back to provider instrument identifiers; their grain is one provider listing observation, not one instrument.

The values are synthetic. The ISIN-shaped values use the `ZZ` prefix and a valid check-digit calculation so structural validation can be demonstrated, but they are not authoritative registered identifiers. No real security identifier should be inferred from these files.

## Reproduction

Run from the repository root:

```bash
python3 scripts/generate_synthetic_providers.py --seed 20261218
```

The script deterministically overwrites the six CSV seeds in `seeds/`. The seed is fixed by default and all dates are fixed relative to the documented Phase 3 as-of date of `2026-12-18`; the generator does not use wall-clock time.

## Raw seed relations

dbt loads the CSVs into the PostgreSQL `raw` schema. Every raw column is explicitly configured as `varchar`, including timestamp, classification, identifier, and numeric-looking fields. This is deliberate: raw ingestion must preserve provider spelling, malformed values, blanks, and leading zeros before later parsing.

### Provider A — `raw.provider_a_instruments`

**Grain:** one Provider A instrument source observation. Duplicate observations can repeat `source_record_id` and `provider_instrument_id`.

| Column | Meaning | Example |
|---|---|---|
| `source_record_id` | Provider source-row key | `000001` |
| `provider_instrument_id` | Instrument-level provider identifier | `A-EQ-0001` |
| `security_name` | Provider security name | `Northstar Energy plc` |
| `security_type` | Provider type vocabulary | `EQUITY`, `FIXED_INCOME` |
| `isin` | Optional synthetic ISIN-shaped value | `ZZ0000000016` |
| `issuer_name` | Provider issuer text | `Northstar Energy plc` |
| `issue_ccy` | Issue/denomination currency | `USD` |
| `maturity_dt` | ISO-like date text; blank for equities | `2031-06-15` |
| `provider_classification` | Provider classification | `STOCK`, `CORP_BOND` |
| `record_status` | Provider lifecycle value | `ACTIVE` |
| `source_updated_at` | UTC timestamp with `T` and `Z` | `2026-11-02T09:19:00Z` |

### Provider B — `raw.provider_b_instruments`

**Grain:** one Provider B instrument source observation. `instrument_code` is instrument-level, not a listing identifier, and is intentionally text-padded.

| Column | Meaning | Example |
|---|---|---|
| `provider_record_key` | Provider source-row key | `B-000001` |
| `instrument_code` | Instrument-level zero-padded identifier | `00000001` |
| `name` | Provider security name | `North Star Energy PLC` |
| `asset_kind` | Provider type vocabulary | `EQ`, `BOND` |
| `isin_code` | Optional synthetic ISIN-shaped value | `ZZ0000000016` |
| `issuer` | Provider issuer text | `North Star Energy PLC` |
| `denomination_currency` | Issue/denomination currency | `USD` |
| `maturity_date` | Slash-formatted date text | `2031/06/15` |
| `class_code` | Provider classification | `EQ_COMMON`, `CORP_NOTE` |
| `lifecycle` | Provider lifecycle value | `LIVE`, `SUSPENDED` |
| `last_refresh` | UTC timestamp with slashes and offset text | `2026/11/06 14:30:00 +0000` |

### Provider C — `raw.provider_c_instruments`

**Grain:** one Provider C instrument source observation. `instrument_ref` is instrument-level; the separate `row_key` identifies the source row.

| Column | Meaning | Example |
|---|---|---|
| `row_key` | Provider source-row key | `C-000001` |
| `instrument_ref` | Instrument-level zero-padded identifier | `00000001` |
| `display_label` | Provider display name | `Northstar Energy Holdings` |
| `kind` | Provider type vocabulary | `SHR`, `DEBT` |
| `global_id` | Optional synthetic ISIN-shaped value | `ZZ0000000016` |
| `issuer_label` | Provider issuer text | `Northstar Energy Holdings` |
| `issue_currency` | Issue/denomination currency | `USD` |
| `maturity` | Date text or blank | `2031-06-15` |
| `category` | Provider classification | `COMMON_STOCK`, `CORPORATE_DEBT` |
| `life_cycle` | Provider lifecycle value | `ACTIVE`, `DELISTED` |
| `modified_at_epoch` | UTC timestamp represented as epoch text | `1794051900` |

### Listing seeds

The listing relations are `raw.provider_a_listings`, `raw.provider_b_listings`, and `raw.provider_c_listings`. Each row is one provider listing observation and contains a provider-specific listing key, an instrument-level provider reference, venue/MIC, local symbol, trading currency, segment/market, status, and provider-specific observation timestamp. A single instrument can therefore have multiple listing rows, including different trading currencies. These raw listing references must not be treated as instrument identifiers, and no listing crosswalk is implemented in this phase.

## Deliberate quality scenarios

The independent manifest in [phase3_expected_scenarios.yml](phase3_expected_scenarios.yml) is the test oracle for the raw data. It covers overlap, multiple listings, issue/trading-currency differences, conflicting values, missing and invalid ISINs, missing attributes, duplicate rows, stale timestamps, ambiguous no-ISIN candidates, missing instrument identifiers, unmapped classifications, and leading-zero preservation.

The raw layer preserves all of these conditions. It does not resolve or reject them. Future phases may record DQ issues before identity or crosswalk creation, but Phase 3 only loads the source observations.
