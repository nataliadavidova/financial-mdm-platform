# Phase 6 — Attribute Survivorship, Golden Records, and Lineage

Phase 6 turns the Phase 5 instrument crosswalk into current instrument golden records. It does not resolve issuers or listings, create SCD Type 2 history, or add incremental/orchestration infrastructure.

## Scope and execution order

The execution contract is:

1. Rebuild Phase 4 normalized observations.
2. Run `scripts/apply_identity_registry.py` to create/reuse durable instrument UUIDs and confirmed mappings.
3. Rebuild Phase 5 matching projections and `marts.instrument_crosswalk`.
4. Rebuild Phase 6 survivorship views, then golden-record, lineage, source-system, currency, priority, and exception tables.
5. Run the Phase 6 scenario tests and reconciliation queries.

`make dbt-phase6` implements this order. The identity schema is database-owned persistent state; dbt owns only rebuildable transformations and output projections. A dbt full-refresh cannot regenerate or delete registry UUIDs.

## Model grains and materializations

| Model | Grain | Materialization |
|---|---|---|
| `int_matched_attribute_candidates` | One matched provider instrument × supported attribute | view |
| `int_attribute_candidate_evaluations` | One candidate with validity/freshness outcome | view |
| `int_eligible_attribute_candidates` | One eligible candidate | view |
| `int_ranked_attribute_candidates` | One matched candidate with rank and rejection rationale | view |
| `int_attribute_conflicts` | One instrument × attribute with multiple eligible values | view |
| `int_winning_attribute_values` | One registry instrument × configured attribute | view |
| `marts.master_instrument` | One active registry instrument | table |
| `marts.instrument_publication_exceptions` | One registry instrument withheld from publication | table |
| `marts.attribute_lineage` | One candidate contribution to one instrument attribute | table |
| `marts.source_system` | One configured provider | table |
| `marts.master_currency` | One configured fiat currency | table |
| `marts.attribute_source_priority` | One source × instrument attribute rule | table |

Only candidates derived from `match_status = 'matched'` decisions enter survivorship. Unresolved and ambiguous rows retain their Phase 5 queue/crosswalk outcomes but cannot contribute canonical attributes.

## Synthetic survivorship rules

The rules are stored in `seeds/survivorship_priority_rules.csv`, not hard-coded in each model. Provider A has priority 1, Provider B priority 2, and Provider C priority 3 for each MVP attribute. The rule table also stores the freshness window, criticality, null policy, validity rule, and rationale.

| Attribute | Validity | Freshness | Critical? | MVP rationale |
|---|---|---:|---|---|
| `isin` | Valid normalized ISIN equal to the registry ISIN | 365 days | No | Identity is already registry-backed; lineage still records the contributing source. |
| `instrument_name` | Nonblank text | 365 days | No | Prefer the primary synthetic provider while allowing fresh fallback. |
| `instrument_type` | `EQUITY` or `BOND` | 365 days | Yes | The MVP only publishes these asset types and needs a stable canonical grain. |
| `issue_currency_code` | Currency exists in the fiat reference | 365 days | Yes | Currency conflicts can change interpretation of denomination, so they block publication. |
| `maturity_date` | ISO date for bonds; not applicable for equities | 730 days | No | Bond maturity is slower-moving; equities deliberately have no maturity. |
| `instrument_status` | Normalized `active` or `inactive` | 90 days | Yes | Current status is operationally sensitive; conflicting values block publication. |

The deterministic order is `priority_rank`, `source_observed_at desc nulls last`, `source_record_id`, then `source_row_hash`. Null and invalid values are rejected before ranking. A stale preferred candidate is excluded, allowing a fresher lower-priority candidate to win.

### Critical conflicts and publication exceptions

For critical attributes, two or more distinct eligible normalized values produce `critical_conflict`. No candidate is selected for that attribute, the golden row retains a null for the affected field, and `publication_status` becomes `publication_exception`. Missing required values also create an exception. This preserves the stable identity while preventing a fabricated golden value.

An exception is not a failed transformation: it is an expected, queryable business outcome. Structural output invariants remain blocking dbt tests.

## Lineage contract

`marts.attribute_lineage` retains both selected and rejected candidates. Each row includes the persistent `instrument_id`, attribute name, source-system UUID/code, source record and provider instrument ID, source field name, raw and normalized values, source update timestamp, eligibility, candidate rank, applied rule, rejection reason, selection rationale, and publication status. The selected rows are the authoritative explanation for the non-null golden attributes.

## Scenario coverage

The independent `tests/` checks cover:

- Provider A winning the Northstar name conflict.
- Provider B supplying Coastal's issue currency after Provider A is blank.
- Juniper's conflicting USD/CAD issue currency becoming a publication exception with no selected currency.
- Stale Provider B data not winning Lumen's status.
- No lineage contribution from unresolved or ambiguous match decisions.
- One selected lineage contribution per selected instrument attribute.
- Exact value agreement between selected lineage and the golden record.
- Registry-to-golden reconciliation and deterministic tie ordering.

Critical tests are ordinary dbt data tests that return violating rows. They can be fault-injected by changing a local table value, observing the expected test failure, and restoring the table with `make dbt-phase6`; no source data or persistent identity state needs to be deleted.

## Limitations

- The source data is synthetic; identifiers are structurally valid project values, not evidence of authoritative registration.
- The current model supports instrument attributes only. Issuer and listing survivorship and listing crosswalks remain deferred.
- The current golden layer is current-state only. It does not reconstruct historical values or historical lineage.
- Rules are static configuration for the MVP. Asset-specific rule families, manual overrides, and a governed rule version history are deferred.
- The identity registry currently creates durable identities for eligible validated ISINs. A reviewed no-ISIN identity workflow remains outside this phase.
