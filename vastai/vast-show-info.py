#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["vastai==1.15.0"]
# ///

"""Show Vast.ai instance or machine details in the offer verbose format."""

import argparse
import math
import sys


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    identifier = parser.add_mutually_exclusive_group(required=True)
    identifier.add_argument(
        "-i",
        "--instance",
        dest="instance_id",
        type=int,
        help="Vast.ai instance ID",
    )
    identifier.add_argument(
        "-m",
        "--machine",
        dest="machine_id",
        type=int,
        help="Vast.ai machine ID",
    )
    return parser.parse_args()


def offer_value(instance: dict, *field_names: str) -> str:
    for field_name in field_names:
        value = instance.get(field_name)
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


def transfer_cost_per_tb(instance: dict, field: str) -> int:
    cost_per_gb = float(instance.get(field) or 0)
    return math.ceil(cost_per_gb * 1000)


def rented_status(instance: dict, machine_lookup: bool) -> str:
    rented = instance.get("rented")
    if isinstance(rented, bool):
        return "yes" if rented else "no"
    if not machine_lookup and instance.get("id") is not None:
        return "yes"
    return "unknown"


def print_instance_info(instance: dict, machine_lookup: bool = False) -> None:
    download_cost = transfer_cost_per_tb(instance, "inet_down_cost")
    upload_cost = transfer_cost_per_tb(instance, "inet_up_cost")
    cpu_ram = format_number(offer_value(instance, "cpu_ram", "ram"), decimals=0)
    gpu_ram = format_number(offer_value(instance, "gpu_ram"), decimals=0)
    gpu_total_ram = format_number(
        offer_value(instance, "gpu_total_ram", "gpu_totalram"), decimals=0
    )
    nvlink_bandwidth = format_number(
        offer_value(instance, "bw_nvlink"),
        decimals=1,
    )
    ram_speed = offer_value(instance, "cpu_ram_speed", "ram_speed", "ram_mhz")
    if ram_speed == "n/a":
        ram_speed = "unknown"

    identifier = (
        f"Machine {offer_value(instance, 'machine_id')}"
        if machine_lookup
        else f"Instance {offer_value(instance, 'id')} "
        f"(machine {offer_value(instance, 'machine_id')})"
    )
    details = (
        f"{identifier}; rented: {rented_status(instance, machine_lookup)}; "
        f"location: {offer_value(instance, 'geolocation', 'country', 'region')}; "
        f"host ID: {offer_value(instance, 'host_id')}",
        "  Price: "
        f"{format_price(offer_value(instance, 'dph_total', 'dph'))}/h; "
        f"minimum bid {format_price(offer_value(instance, 'min_bid'))}/h; "
        f"transfer ${download_cost} down / ${upload_cost} up per TB; "
        f"storage {format_price(offer_value(instance, 'storage_cost'))}",
        "  CPU: "
        f"{offer_value(instance, 'cpu_name', 'cpu_model')}; "
        f"{offer_value(instance, 'cpu_cores', 'cpu_cores_effective', 'cpu_count')} cores; "
        f"{format_number(offer_value(instance, 'cpu_ghz'), decimals=1)} GHz; "
        f"architecture {offer_value(instance, 'cpu_arch')}",
        f"  System RAM: {cpu_ram} MB; speed {ram_speed}",
        "  GPU: "
        f"{offer_value(instance, 'num_gpus')} x {offer_value(instance, 'gpu_name')}; "
        f"{gpu_ram} MB each ({gpu_total_ram} MB total); "
        f"architecture {offer_value(instance, 'gpu_arch')}; "
        f"compute capability {offer_value(instance, 'compute_cap')}; "
        f"memory {format_number(offer_value(instance, 'gpu_mem_bw'), decimals=1)} GB/s; "
        f"power {format_number(offer_value(instance, 'gpu_max_power'), decimals=0)} W; "
        f"temperature {format_number(offer_value(instance, 'gpu_max_temp'), decimals=0)} °C",
        "  Links: "
        f"PCIe gen {offer_value(instance, 'pci_gen')}, "
        f"{format_number(offer_value(instance, 'pcie_bw'), decimals=1)} GB/s; "
        f"NVLink bandwidth {nvlink_bandwidth} GB/s",
    )
    print("\n".join(details))


def main() -> int:
    args = parse_args()

    try:
        from vastai import VastAI
    except ImportError:
        print(
            "The Vast.ai SDK is required; install it with: python3 -m pip install vastai",
            file=sys.stderr,
        )
        return 2

    client = VastAI(raw=True, quiet=True)
    machine_lookup = args.machine_id is not None
    if machine_lookup:
        offers = client.search_offers(
            query=f"machine_id={args.machine_id}",
            no_default=True,
        )
        if not offers:
            print(
                f"error: no offer found for machine {args.machine_id}",
                file=sys.stderr,
            )
            return 1
        instance = offers[0]
    else:
        instance = client.show_instance(args.instance_id)
        if instance is None:
            print(
                f"error: instance {args.instance_id} not found or inaccessible",
                file=sys.stderr,
            )
            return 1

    print_instance_info(instance, machine_lookup=machine_lookup)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
