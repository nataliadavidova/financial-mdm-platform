#!/usr/bin/env python3
"""Generate deterministic raw CSV seeds for three synthetic providers.

The generated data is intentionally imperfect. It is raw source material for
the Phase 3 dbt seed layer, not a canonicalized or deduplicated dataset.
"""

from __future__ import annotations

import argparse
import csv
import random
from datetime import datetime, timedelta, timezone
from pathlib import Path


DEFAULT_SEED = 20261218
GENERATOR_VERSION = "phase3-v1"


def make_isin(number: int) -> str:
    """Return a structurally valid but intentionally non-authoritative ISIN.

    ``ZZ`` is used as a synthetic country prefix. The check digit follows the
    ISIN/Luhn calculation, but the identifier is not a registered security ID.
    """

    body = f"ZZ{number:09d}"
    expanded = "".join(str(ord(char) - 55) if char.isalpha() else char for char in body)
    total = 0
    for position, character in enumerate(reversed(expanded)):
        value = int(character)
        if position % 2 == 0:
            value *= 2
        total += value // 10 + value % 10
    return f"{body}{(10 - total % 10) % 10}"


def invalid_isin(number: int) -> str:
    valid = make_isin(number)
    wrong_check_digit = "0" if valid[-1] != "0" else "1"
    return f"{valid[:-1]}{wrong_check_digit}"


def instrument_universe() -> list[dict[str, str | int]]:
    equity_names = [
        ("Northstar Energy PLC", "Northstar Energy plc"),
        ("Blue Harbor Bank", "Blue Harbor Bank"),
        ("Cedar Retail Group", "Cedar Retail Group"),
        ("Delta Mobility Co", "Delta Mobility Co"),
        ("Ember Telecom", "Ember Telecom"),
        ("Frontier Health", "Frontier Health"),
        ("Greenfield Foods", "Greenfield Foods"),
        ("Horizon Software", "Horizon Software"),
        ("Indigo Minerals", "Indigo Minerals"),
        ("Juniper Utilities", "Juniper Utilities"),
        ("Keystone Logistics", "Keystone Logistics"),
        ("Lumen Media", "Lumen Media"),
        ("Meridian Water", "Meridian Water"),
        ("Nova Materials", "Nova Materials"),
        ("Orion Aerospace", "Orion Aerospace"),
        ("Pinecrest Insurance", "Pinecrest Insurance"),
        ("Quartz Semiconductors", "Quartz Semiconductors"),
        ("Riverstone Apparel", "Riverstone Apparel"),
        ("Summit Hotels", "Summit Hotels"),
        ("Terra Agri", "Terra Agri"),
        ("Union Rail Holdings Class A", "Union Rail Holdings"),
        ("Union Rail Holdings Class B", "Union Rail Holdings"),
        ("Vertex Robotics", "Vertex Robotics"),
        ("Westlake Pharma", "Westlake Pharma"),
    ]
    bond_names = [
        ("Atlas Treasury 2028", "Atlas Treasury"),
        ("Beacon Treasury 2030", "Beacon Treasury"),
        ("Coastal Infrastructure 2029", "Coastal Infrastructure"),
        ("Dawn Municipal 2031", "Dawn Municipal"),
        ("Evergreen Power 2032", "Evergreen Power"),
        ("Falcon Financial 2027", "Falcon Financial"),
        ("Granite Industrial 2033", "Granite Industrial"),
        ("Harbor Telecom 2030", "Harbor Telecom"),
        ("Ironwood Rail 2034", "Ironwood Rail"),
        ("Jubilee Bank 2028", "Jubilee Bank"),
        ("Kestrel Auto 2032", "Kestrel Auto"),
        ("Lakeside Housing 2031", "Lakeside Housing"),
    ]

    instruments: list[dict[str, str | int]] = []
    for number, (name, issuer) in enumerate(equity_names + bond_names, start=1):
        is_bond = number > len(equity_names)
        issue_currency = {
            1: "USD",
            4: "USD",
            5: "USD",
            10: "USD",
            21: "GBP",
            22: "GBP",
            25: "USD",
            26: "USD",
            27: "EUR",
            28: "USD",
            29: "EUR",
            30: "USD",
            31: "USD",
            32: "EUR",
            33: "USD",
            34: "GBP",
            35: "USD",
            36: "EUR",
        }.get(number, "USD")
        maturity = "" if not is_bond else f"{2027 + (number % 8)}-06-15"
        instruments.append(
            {
                "number": number,
                "instrument_type": "BOND" if is_bond else "EQUITY",
                "name": name,
                "issuer": issuer,
                "issue_currency": issue_currency,
                "maturity": maturity,
                "isin": make_isin(number),
            }
        )
    return instruments


def provider_a_instruments(universe: list[dict[str, str | int]], rng: random.Random) -> list[dict[str, str]]:
    rows: list[dict[str, str]] = []
    for item in universe[:30]:
        number = int(item["number"])
        row = {
            "source_record_id": f"{number:06d}",
            "provider_instrument_id": f"A-{('BD' if item['instrument_type'] == 'BOND' else 'EQ')}-{number:04d}",
            "security_name": "Northstar Energy plc" if number == 1 else str(item["name"]),
            "security_type": "FIXED_INCOME" if item["instrument_type"] == "BOND" else "EQUITY",
            "isin": "" if number == 18 else invalid_isin(number) if number == 28 else str(item["isin"]),
            "issuer_name": "" if number == 18 else str(item["issuer"]),
            "issue_ccy": "" if number == 27 else str(item["issue_currency"]),
            "maturity_dt": str(item["maturity"]),
            "provider_classification": (
                "GOVT_BOND" if number in {25, 26} else "CORP_BOND" if item["instrument_type"] == "BOND" else "STOCK"
            ),
            "record_status": "INACTIVE" if number == 30 else "ACTIVE",
            "source_updated_at": _iso_timestamp(rng, 2026, 11, 1, 9, 15, number),
        }
        rows.append(row)
        if number == 6:
            rows.append(row.copy())
    return rows


def provider_b_instruments(universe: list[dict[str, str | int]], rng: random.Random) -> list[dict[str, str]]:
    rows: list[dict[str, str]] = []
    for row_number, item in enumerate(universe, start=1):
        number = int(item["number"])
        rows.append(
            {
                "provider_record_key": f"B-{row_number:06d}",
                "instrument_code": "" if number == 22 else f"{number:08d}",
                "name": (
                    "North Star Energy PLC"
                    if number == 1
                    else "Delta Mobility Incorporated"
                    if number == 4
                    else "Union Rail Holdings Common"
                    if number in {21, 22}
                    else str(item["name"])
                ),
                "asset_kind": "BOND" if item["instrument_type"] == "BOND" else "EQ",
                "isin_code": "" if number in {3, 21, 22} else str(item["isin"]),
                "issuer": "" if number == 13 else str(item["issuer"]),
                "denomination_currency": "CAD" if number == 10 else str(item["issue_currency"]),
                "maturity_date": _slash_date(str(item["maturity"])),
                "class_code": (
                    "MORTGAGE_NOTE"
                    if number == 36
                    else "GOVT_NOTE"
                    if number in {25, 26}
                    else "CORP_NOTE"
                    if item["instrument_type"] == "BOND"
                    else "EQ_COMMON"
                ),
                "lifecycle": "SUSPENDED" if number == 34 else "LIVE",
                "last_refresh": (
                    "2024/01/15 14:30:00 +0000"
                    if number == 12
                    else _slash_timestamp(rng, 2026, 11, 5, 14, 30, row_number)
                ),
            }
        )
    return rows


def provider_c_instruments(universe: list[dict[str, str | int]], rng: random.Random) -> list[dict[str, str]]:
    selected = provider_c_coverage(universe)
    rows: list[dict[str, str]] = []
    for row_number, item in enumerate(selected, start=1):
        number = int(item["number"])
        row = {
            "row_key": f"C-{row_number:06d}",
            "instrument_ref": "" if number == 22 else f"{number:08d}",
            "display_label": (
                "Northstar Energy Holdings"
                if number == 1
                else "Union Rail Holdings Common"
                if number in {21, 22}
                else str(item["name"])
            ),
            "kind": "DEBT" if item["instrument_type"] == "BOND" else "SHR",
            "global_id": "" if number == 24 else invalid_isin(number) if number == 7 else str(item["isin"]),
            "issuer_label": "" if number == 13 else str(item["issuer"]),
            "issue_currency": "CAD" if number == 10 else "" if number == 13 else str(item["issue_currency"]),
            "maturity": str(item["maturity"]),
            "category": (
                "REIT_COMMON"
                if number == 24
                else "MORTGAGE_NOTE"
                if number == 36
                else "TREASURY"
                if number in {25, 26}
                else "CORPORATE_DEBT"
                if item["instrument_type"] == "BOND"
                else "COMMON_STOCK"
            ),
            "life_cycle": "DELISTED" if number == 29 else "ACTIVE",
            "modified_at_epoch": _epoch_timestamp(rng, 2026, 11, 7, 11, 45, row_number, stale=number == 27),
        }
        rows.append(row)
        if number == 11:
            rows.append(row.copy())
    return rows


def listing_specs(number: int) -> list[tuple[str, str, str, str]]:
    symbol = {
        1: "NSTAR",
        2: "BHBK",
        3: "CEDR",
        4: "DELT",
        5: "EMBR",
        6: "FRHT",
        7: "GRFD",
        8: "HZON",
        9: "INDG",
        10: "JUNU",
        11: "KEYS",
        12: "LUME",
        13: "MERW",
        14: "NOVA",
        15: "ORAS",
        16: "PINE",
        17: "QSEM",
        18: "RIVR",
        19: "SUMH",
        20: "TERR",
        21: "UNRA",
        22: "UNRB",
        23: "VERT",
        24: "WEST",
    }.get(number, f"BD{number:02d}")
    default_currency = "EUR" if number in {13, 27, 32, 36} else "USD"
    default_mic = "XNAS" if number % 3 == 0 else "XNYS"
    specs = [(default_mic, symbol, default_currency, "MAIN")]
    if number == 1:
        specs.append(("XETR", symbol, "EUR", "MAIN"))
    if number in {4, 5}:
        specs.append(("XLON", symbol, "GBP", "MAIN"))
    if number == 8:
        specs.append(("XPAR", symbol, "EUR", "MAIN"))
    if number == 27:
        specs.append(("XLON", symbol, "GBP", "MAIN"))
    return specs


def provider_a_listings(universe: list[dict[str, str | int]]) -> list[dict[str, str]]:
    rows: list[dict[str, str]] = []
    record_number = 1
    for item in universe[:30]:
        number = int(item["number"])
        for mic, symbol, currency, segment in listing_specs(number):
            rows.append(
                {
                    "source_listing_record_id": f"{record_number:06d}",
                    "provider_instrument_id": f"A-{('BD' if item['instrument_type'] == 'BOND' else 'EQ')}-{number:04d}",
                    "listing_id": f"A-LST-{record_number:06d}",
                    "mic": mic,
                    "local_symbol": symbol,
                    "trade_ccy": currency,
                    "segment": segment,
                    "listing_status": "ACTIVE",
                    "observed_at": "2026-11-10",
                }
            )
            record_number += 1
    return rows


def provider_b_listings(universe: list[dict[str, str | int]]) -> list[dict[str, str]]:
    rows: list[dict[str, str]] = []
    record_number = 1
    for item in universe:
        number = int(item["number"])
        for mic, symbol, currency, segment in listing_specs(number)[: 2 if number in {5, 10} else 1]:
            rows.append(
                {
                    "listing_record_key": f"B-L-{record_number:06d}",
                    "instrument_code": "" if number == 22 else f"{number:08d}",
                    "exchange_code": mic,
                    "ticker": symbol,
                    "quote_currency": currency,
                    "market_segment": segment,
                    "status": "LIVE",
                    "observed_timestamp": "2026-11-11 12:00:00 +0000",
                }
            )
            record_number += 1
    return rows


def provider_c_listings(universe: list[dict[str, str | int]]) -> list[dict[str, str]]:
    rows: list[dict[str, str]] = []
    record_number = 1
    for item in provider_c_coverage(universe):
        number = int(item["number"])
        if number == 22:
            continue
        for mic, symbol, currency, segment in listing_specs(number)[: 2 if number in {1, 4} else 1]:
            rows.append(
                {
                    "listing_key": f"C-L-{record_number:06d}",
                    "instrument_ref": f"{number:08d}",
                    "venue_code": mic,
                    "symbol": symbol,
                    "trading_currency": currency,
                    "market": segment,
                    "life_cycle": "ACTIVE",
                    "as_of_epoch": str(int(datetime(2026, 11, 12, 12, 0, tzinfo=timezone.utc).timestamp())),
                }
            )
            record_number += 1
    return rows


def provider_c_coverage(universe: list[dict[str, str | int]]) -> list[dict[str, str | int]]:
    """Provider C covers equities, one stale bond, and the final bond group."""

    return universe[:24] + [universe[26]] + universe[28:]


def _iso_timestamp(rng: random.Random, year: int, month: int, day: int, hour: int, minute: int, offset: int) -> str:
    value = datetime(year, month, day, hour, minute, tzinfo=timezone.utc) + timedelta(
        days=offset % 7, minutes=rng.randint(0, 9)
    )
    return value.strftime("%Y-%m-%dT%H:%M:%SZ")


def _slash_timestamp(rng: random.Random, year: int, month: int, day: int, hour: int, minute: int, offset: int) -> str:
    value = datetime(year, month, day, hour, minute, tzinfo=timezone.utc) + timedelta(
        days=offset % 5, minutes=rng.randint(0, 9)
    )
    return value.strftime("%Y/%m/%d %H:%M:%S +0000")


def _epoch_timestamp(
    rng: random.Random,
    year: int,
    month: int,
    day: int,
    hour: int,
    minute: int,
    offset: int,
    *,
    stale: bool = False,
) -> str:
    base = datetime(2024, 6, 1, hour, minute, tzinfo=timezone.utc) if stale else datetime(year, month, day, hour, minute, tzinfo=timezone.utc)
    value = base + timedelta(days=offset % 6, minutes=rng.randint(0, 9))
    return str(int(value.timestamp()))


def _slash_date(value: str) -> str:
    return "" if not value else value.replace("-", "/")


def write_csv(path: Path, rows: list[dict[str, str]], fieldnames: list[str]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def generate(output_dir: Path, seed: int) -> None:
    rng = random.Random(seed)
    universe = instrument_universe()

    outputs = {
        "provider_a_instruments.csv": (
            provider_a_instruments(universe, rng),
            [
                "source_record_id",
                "provider_instrument_id",
                "security_name",
                "security_type",
                "isin",
                "issuer_name",
                "issue_ccy",
                "maturity_dt",
                "provider_classification",
                "record_status",
                "source_updated_at",
            ],
        ),
        "provider_b_instruments.csv": (
            provider_b_instruments(universe, rng),
            [
                "provider_record_key",
                "instrument_code",
                "name",
                "asset_kind",
                "isin_code",
                "issuer",
                "denomination_currency",
                "maturity_date",
                "class_code",
                "lifecycle",
                "last_refresh",
            ],
        ),
        "provider_c_instruments.csv": (
            provider_c_instruments(universe, rng),
            [
                "row_key",
                "instrument_ref",
                "display_label",
                "kind",
                "global_id",
                "issuer_label",
                "issue_currency",
                "maturity",
                "category",
                "life_cycle",
                "modified_at_epoch",
            ],
        ),
        "provider_a_listings.csv": (
            provider_a_listings(universe),
            [
                "source_listing_record_id",
                "provider_instrument_id",
                "listing_id",
                "mic",
                "local_symbol",
                "trade_ccy",
                "segment",
                "listing_status",
                "observed_at",
            ],
        ),
        "provider_b_listings.csv": (
            provider_b_listings(universe),
            [
                "listing_record_key",
                "instrument_code",
                "exchange_code",
                "ticker",
                "quote_currency",
                "market_segment",
                "status",
                "observed_timestamp",
            ],
        ),
        "provider_c_listings.csv": (
            provider_c_listings(universe),
            [
                "listing_key",
                "instrument_ref",
                "venue_code",
                "symbol",
                "trading_currency",
                "market",
                "life_cycle",
                "as_of_epoch",
            ],
        ),
    }
    for filename, (rows, fieldnames) in outputs.items():
        write_csv(output_dir / filename, rows, fieldnames)

def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path("seeds"))
    parser.add_argument("--seed", type=int, default=DEFAULT_SEED)
    args = parser.parse_args()
    generate(args.output_dir, args.seed)
    print(f"Generated {GENERATOR_VERSION} provider seeds in {args.output_dir} using seed {args.seed}.")


if __name__ == "__main__":
    main()
