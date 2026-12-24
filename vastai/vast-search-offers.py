#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["vastai==1.15.0"]
# ///

"""Search Vast.ai offers and print candidates as tab-separated rows.

Each stdout line contains only the offer ID. Detailed offer information, when
requested with ``--verbose``, is written to standard error.

Requires the official ``vastai`` Python package and a configured Vast.ai API key.
Provide either ``--query`` or ``--model-file``, plus ``--max-tb-price`` and
``--blacklist``. Optionally, ``--liked-hosts`` prioritizes offers from listed
machine IDs without excluding other hosts.
"""

import argparse
import shlex
import sys
from pathlib import Path

from vast_info import format_offer_info, transfer_cost_per_tb


MAX_OFFERS = 5


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    query_source = parser.add_mutually_exclusive_group(required=True)
    query_source.add_argument("--query", help="Vast.ai offer query string")
    query_source.add_argument(
        "--model-file",
        type=Path,
        help="Model settings file used to construct the offer query",
    )
    parser.add_argument(
        "--max-tb-price",
        type=float,
        help="Maximum allowed transfer price in dollars per TB",
        default=8.0,
    )
    parser.add_argument(
        "--blacklist",
        type=Path,
        help="File containing blacklisted machine IDs",
        default=None,
    )
    parser.add_argument(
        "--liked-hosts",
        type=Path,
        help="File containing machine IDs to prioritize",
        default=None,
    )
    parser.add_argument(
        "--verbose",
        action="store_true",
        help="Print detailed offer specifications to standard error",
    )
    return parser.parse_args()


def load_model_settings(path: Path) -> dict[str, str]:
    settings = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        parts = shlex.split(line, comments=True)
        if not parts:
            continue

        name, separator, value = parts[0].partition("=")
        if separator and name.isidentifier():
            settings[name] = value

    return settings


def query_from_model_file(path: Path) -> str:
    settings = load_model_settings(path)
    required_settings = ("MIN_VRAM", "DISK", "MAX_PRICE", "GPU_NAMES")
    missing_settings = [name for name in required_settings if name not in settings]
    if missing_settings:
        missing = ", ".join(missing_settings)
        raise ValueError(f"model settings file is missing required values: {missing}")

    num_gpus = settings.get("NUM_GPUS", "1")
    min_vram = int(settings["MIN_VRAM"])  # vastai SDK  is wrong. Setting min_vram is MB, searches nothing so use GB.
    disk = settings["DISK"]
    max_price = settings["MAX_PRICE"]
    gpu_names = settings["GPU_NAMES"]
    require_nvlink = int(num_gpus) > 1 and nvlink_required(settings)

    return (
        f"num_gpus={num_gpus} "
        "verified=True "
        "rentable=True "
        "reliability>0.98 "
        "direct_port_count>=2 "
        "inet_down>=300 cuda_vers>=12.0 "
        f"gpu_ram>={min_vram} "
        f"disk_space>={disk} "
        f"dph<={max_price} "
        f"gpu_name in [{gpu_names}]"
        + (" bw_nvlink>0" if require_nvlink else "")
    )


def nvlink_required(settings: dict[str, str]) -> bool:
    """Return True when the model file requests NVLink (NV_LINK=true)."""
    return settings.get("NV_LINK", "false").strip().lower() == "true"


def load_machine_ids(path: Path) -> set[str]:
    """Read a set of numeric machine IDs from a line-oriented file."""
    if not path.exists():
        return set()

    machine_ids = set()
    for line_number, line in enumerate(
        path.read_text(encoding="utf-8").splitlines(), start=1
    ):
        machine_id = line.strip()
        if not machine_id:
            continue
        if not machine_id.isascii() or not machine_id.isdecimal():
            raise ValueError(
                f"{path}:{line_number}: expected a numeric machine ID, got {line!r}"
            )
        machine_ids.add(machine_id)

    return machine_ids


def main() -> int:
    args = parse_args()

    model_settings: dict[str, str] = {}
    try:
        if args.model_file:
            model_settings = load_model_settings(args.model_file)
            query = query_from_model_file(args.model_file)
        else:
            query = args.query
    except (OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2

    try:
        from vastai import VastAI
    except ImportError:
        print(
            "The Vast.ai SDK is required; install it with: python3 -m pip install vastai",
            file=sys.stderr,
        )
        return 2

    client = VastAI(raw=True, quiet=True)
    if args.verbose:
        print(f"Query sent to API (order=dph+): {query}", file=sys.stderr)
    offers = client.search_offers(query=query, order="dph+")
    try:
        blacklist = load_machine_ids(args.blacklist) if args.blacklist else set()
        liked_hosts = load_machine_ids(args.liked_hosts) if args.liked_hosts else set()
    except (OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2

    offers = sorted(
        offers,
        key=lambda offer: str(offer.get("machine_id")) not in liked_hosts,
    )
    accepted = 0

    for offer in offers:
        offer_id = offer.get("id")
        machine_id = offer.get("machine_id")
        download_cost = transfer_cost_per_tb(offer, "inet_down_cost")
        upload_cost = transfer_cost_per_tb(offer, "inet_up_cost")

        if args.verbose:
            print(
                format_offer_info(offer, download_cost, upload_cost),
                file=sys.stderr,
            )

        if str(machine_id) in blacklist:
            print(
                f"rejected offer {offer_id}: machine {machine_id} is blacklisted",
                file=sys.stderr,
            )
            continue

        if download_cost > args.max_tb_price or upload_cost > args.max_tb_price:
            print(
                f"rejected offer {offer_id}: transfer down {download_cost} / "
                f"up {upload_cost} $/TB, limit {args.max_tb_price:g}",
                file=sys.stderr,
            )
            continue

        print(offer_id)
        accepted += 1
        if accepted >= MAX_OFFERS:
            break

    return 0


if __name__ == "__main__":
    raise SystemExit(main())