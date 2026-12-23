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
import math
import shlex
import sys
from pathlib import Path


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
    min_vram = settings["MIN_VRAM"]
    disk = settings["DISK"]
    max_price = settings["MAX_PRICE"]
    gpu_names = settings["GPU_NAMES"]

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
    )


def nvlink_required(settings: dict[str, str]) -> bool:
    """Return True when the model file requests NVLink (NV_LINK=true)."""
    return settings.get("NV_LINK", "false").strip().lower() == "true"


def has_nvlink(offer: dict) -> bool:
    """Return True when the offer reports a non-zero NVLink bandwidth."""
    for field_name in ("bw_nvlink", "gpu_nvlink", "nvlink_bw", "nvlink"):
        value = offer.get(field_name)
        if value is None:
            continue
        try:
            return float(value) > 0
        except (TypeError, ValueError):
            continue
    return False


def load_blacklist(path: Path) -> set[str]:
    if not path.exists():
        return set()
    return set(path.read_text(encoding="utf-8").splitlines())


def load_liked_hosts(path: Path) -> set[str]:
    if not path.exists():
        return set()
    return {
        machine_id.strip()
        for machine_id in path.read_text(encoding="utf-8").splitlines()
        if machine_id.strip()
    }


def transfer_cost_per_tb(offer: dict, field: str) -> int:
    cost_per_gb = float(offer.get(field) or 0)
    return math.ceil(cost_per_gb * 1000)


def offer_value(offer: dict, *field_names: str) -> str:
    for field_name in field_names:
        value = offer.get(field_name)
        if value is not None:
            return str(value)
    return "n/a"


def format_number(value: str, decimals: int = 2) -> str:
    if value == "n/a":
        return value
    try:
        number = float(value)
    except ValueError:
        return value

    formatted = f"{number:,.{decimals}f}"
    if "." in formatted:
        formatted = formatted.rstrip("0").rstrip(".")
    return formatted


def format_price(value: str) -> str:
    if value == "n/a":
        return value

    formatted = format_number(value, decimals=4)
    if "." not in formatted:
        formatted += ".00"
    else:
        decimal_places = len(formatted.partition(".")[2])
        formatted += "0" * max(0, 2 - decimal_places)
    return f"${formatted}"


def print_verbose_offer(offer: dict, download_cost: int, upload_cost: int) -> None:
    cpu_ram = format_number(offer_value(offer, "cpu_ram", "ram"), decimals=0)
    gpu_ram = format_number(offer_value(offer, "gpu_ram"), decimals=0)
    gpu_total_ram = format_number(offer_value(offer, "gpu_total_ram"), decimals=0)
    nvlink_bandwidth = format_number(
        offer_value(offer, "bw_nvlink", "gpu_nvlink", "nvlink_bw", "nvlink"),
        decimals=1,
    )
    ram_speed = offer_value(offer, "cpu_ram_speed", "ram_speed", "ram_mhz")
    if ram_speed == "n/a":
        ram_speed = "unknown"

    details = (
        f"Offer {offer_value(offer, 'id')} (machine {offer_value(offer, 'machine_id')})",
        "  Price: "
        f"{format_price(offer_value(offer, 'dph_total', 'dph'))}/h; "
        f"minimum bid {format_price(offer_value(offer, 'min_bid'))}/h; "
        f"transfer ${download_cost} down / ${upload_cost} up per TB; "
        f"storage {format_price(offer_value(offer, 'storage_cost'))}",
        "  CPU: "
        f"{offer_value(offer, 'cpu_name', 'cpu_model')}; "
        f"{offer_value(offer, 'cpu_cores', 'cpu_cores_effective', 'cpu_count')} cores; "
        f"{format_number(offer_value(offer, 'cpu_ghz'), decimals=1)} GHz; "
        f"architecture {offer_value(offer, 'cpu_arch')}",
        f"  System RAM: {cpu_ram} MB; speed {ram_speed}",
        "  GPU: "
        f"{offer_value(offer, 'num_gpus')} x {offer_value(offer, 'gpu_name')}; "
        f"{gpu_ram} MB each ({gpu_total_ram} MB total); "
        f"architecture {offer_value(offer, 'gpu_arch')}; "
        f"compute capability {offer_value(offer, 'compute_cap')}; "
        f"memory {format_number(offer_value(offer, 'gpu_mem_bw'), decimals=1)} GB/s; "
        f"power {format_number(offer_value(offer, 'gpu_max_power'), decimals=0)} W; "
        f"temperature {format_number(offer_value(offer, 'gpu_max_temp'), decimals=0)} °C",
        "  Links: "
        f"PCIe gen {offer_value(offer, 'pci_gen')}, "
        f"{format_number(offer_value(offer, 'pcie_bw'), decimals=1)} GB/s; "
        f"NVLink bandwidth {nvlink_bandwidth} GB/s",
    )
    print("\n".join(details), file=sys.stderr)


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

    num_gpus = int(model_settings.get("NUM_GPUS", "1"))
    require_nvlink = num_gpus > 1 and nvlink_required(model_settings)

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
    blacklist = load_blacklist(args.blacklist) if args.blacklist else set()
    liked_hosts = load_liked_hosts(args.liked_hosts) if args.liked_hosts else set()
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
            print_verbose_offer(offer, download_cost, upload_cost)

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

        if require_nvlink and not has_nvlink(offer):
            print(
                f"rejected offer {offer_id}: NVLink required (NV_LINK=true) "
                "but the machine has no NVLink",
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