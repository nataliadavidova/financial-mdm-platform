SHELL := /bin/sh
COMPOSE ?= docker compose

.PHONY: up down ps logs generate-data dbt-debug dbt-parse dbt-compile dbt-seed dbt-phase4 identity-update dbt-phase5 phase5 dbt-phase6 phase6 dbt-phase7 phase7 dbt-phase8 phase8 dbt-phase9 phase9 metricflow-build metricflow-validate metricflow-query phase10 query-smoke validate token-usage-test token-usage-report

up:
	$(COMPOSE) up -d --build postgres dbt

down:
	$(COMPOSE) down

ps:
	$(COMPOSE) ps

logs:
	$(COMPOSE) logs -f postgres dbt

generate-data:
	python3 scripts/generate_synthetic_providers.py --seed $${SYNTHETIC_SEED:-20261218}

dbt-debug:
	$(COMPOSE) run --rm dbt dbt debug

dbt-parse:
	$(COMPOSE) run --rm dbt dbt parse

dbt-compile:
	$(COMPOSE) run --rm dbt dbt compile

dbt-seed:
	$(COMPOSE) run --rm dbt dbt seed --full-refresh --threads 1

dbt-phase4:
	$(COMPOSE) run --rm dbt dbt build --select path:models/staging path:models/intermediate --exclude tag:phase5

identity-update:
	$(COMPOSE) run --rm dbt python scripts/apply_identity_registry.py

dbt-phase5:
	$(COMPOSE) run --rm dbt dbt build --select path:models/matching instrument_crosswalk

phase5: dbt-phase4 identity-update dbt-phase5

dbt-phase6: dbt-phase4 identity-update
	$(COMPOSE) run --rm dbt dbt seed --full-refresh
	$(COMPOSE) run --rm dbt dbt build --select path:models/staging path:models/intermediate path:models/matching path:models/reference path:models/survivorship path:models/marts --exclude tag:phase5 tag:phase8 tag:phase9

phase6: dbt-phase6

dbt-phase7: dbt-phase6
	$(COMPOSE) run --rm dbt dbt test --select tag:phase7

phase7: dbt-phase7

dbt-phase8: dbt-phase7
	$(COMPOSE) run --rm dbt dbt run --full-refresh --select path:models/incremental
	$(COMPOSE) run --rm dbt dbt test --select tag:phase8

phase8: dbt-phase8

dbt-phase9: dbt-phase8
	$(COMPOSE) run --rm dbt dbt snapshot --select master_instrument_snapshot
	$(COMPOSE) run --rm dbt dbt test --select tag:phase9 master_instrument_snapshot

phase9: dbt-phase9

metricflow-build:
	$(COMPOSE) run --rm dbt dbt build --select metricflow_time_spine

metricflow-validate:
	$(COMPOSE) run --rm dbt dbt parse
	$(COMPOSE) run --rm dbt dbt compile
	$(COMPOSE) run --rm dbt mf validate-configs

metricflow-query:
	$(COMPOSE) run --rm dbt mf query --metrics $${METRICS:-total_instruments} $${GROUP_BY:+--group-by $$GROUP_BY} $${WHERE:+--where "$$WHERE"}

phase10: metricflow-build metricflow-validate

dbt-build:
	$(COMPOSE) run --rm dbt dbt build

query-smoke:
	$(COMPOSE) exec -T postgres sh -c 'psql -U "$$POSTGRES_USER" -d "$$POSTGRES_DB" -c "select smoke_test_id, project_name from marts.smoke_test;"'

validate: dbt-debug dbt-parse dbt-seed phase9 metricflow-validate query-smoke

token-usage-test:
	python3 -m unittest tests/test_token_usage.py

token-usage-report:
	python3 scripts/token_usage.py report --config config/token_budget.json
