"""Formatting helpers for Vast.ai offer, instance, and machine data."""

import math


def _value(record: dict, *field_names: str) -> str:
    for field_name in field_names:
        value = record.get(field_name)
        if value is not None:
            return str(value)
    return "n/a"


def _format_number(value: str, decimals: int = 2) -> str:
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


def _format_price(value: str) -> str:
    if value == "n/a":
        return value

    formatted = _format_number(value, decimals=4)
    if "." not in formatted:
        formatted += ".00"
    else:
        decimal_places = len(formatted.partition(".")[2])
        formatted += "0" * max(0, 2 - decimal_places)
    return f"${formatted}"


def transfer_cost_per_tb(record: dict, field: str) -> int:
    """Convert a transfer cost in dollars per GB into dollars per TB."""
    cost_per_gb = float(record.get(field) or 0)
    return math.ceil(cost_per_gb * 1000)


def _rented_status(record: dict, machine_lookup: bool) -> str:
    rented = record.get("rented")
    if isinstance(rented, bool):
        return "yes" if rented else "no"
    if not machine_lookup and record.get("id") is not None:
        return "yes"
    return "unknown"


def _format_details(
    record: dict,
    heading: str,
    download_cost: int,
    upload_cost: int,
    machine_lookup: bool = False,
) -> str:
    cpu_ram = _format_number(_value(record, "cpu_ram", "ram"), decimals=0)
    gpu_ram = _format_number(_value(record, "gpu_ram"), decimals=0)
    gpu_total_ram = _format_number(
        _value(record, "gpu_total_ram", "gpu_totalram"), decimals=0
    )
    nvlink_bandwidth = _format_number(
        _value(record, "bw_nvlink", "gpu_nvlink", "nvlink_bw", "nvlink"),
        decimals=1,
    )
    ram_speed = _value(record, "cpu_ram_speed", "ram_speed", "ram_mhz")
    if ram_speed == "n/a":
        ram_speed = "unknown"

    if machine_lookup:
        heading = (
            f"{heading}; rented: {_rented_status(record, machine_lookup)}; "
            f"location: {_value(record, 'geolocation', 'country', 'region')}; "
            f"host ID: {_value(record, 'host_id')}"
        )

    details = (
        heading,
        "  Price: "
        f"{_format_price(_value(record, 'dph_total', 'dph'))}/h; "
        f"minimum bid {_format_price(_value(record, 'min_bid'))}/h; "
        f"transfer ${download_cost} down / ${upload_cost} up per TB; "
        f"storage {_format_price(_value(record, 'storage_cost'))}",
        "  CPU: "
        f"{_value(record, 'cpu_name', 'cpu_model')}; "
        f"{_value(record, 'cpu_cores', 'cpu_cores_effective', 'cpu_count')} cores; "
        f"{_format_number(_value(record, 'cpu_ghz'), decimals=1)} GHz; "
        f"architecture {_value(record, 'cpu_arch')}",
        f"  System RAM: {cpu_ram} MB; speed {ram_speed}",
        "  GPU: "
        f"{_value(record, 'num_gpus')} x {_value(record, 'gpu_name')}; "
        f"{gpu_ram} MB each ({gpu_total_ram} MB total); "
        f"architecture {_value(record, 'gpu_arch')}; "
        f"compute capability {_value(record, 'compute_cap')}; "
        f"memory {_format_number(_value(record, 'gpu_mem_bw'), decimals=1)} GB/s; "
        f"power {_format_number(_value(record, 'gpu_max_power'), decimals=0)} W; "
        f"temperature {_format_number(_value(record, 'gpu_max_temp'), decimals=0)} °C",
        "  Links: "
        f"PCIe gen {_value(record, 'pci_gen')}, "
        f"{_format_number(_value(record, 'pcie_bw'), decimals=1)} GB/s; "
        f"NVLink bandwidth {nvlink_bandwidth} GB/s",
    )
    return "\n".join(details)


def format_offer_info(offer: dict, download_cost: int, upload_cost: int) -> str:
    """Format an offer using the verbose details layout."""
    heading = (
        f"Offer {_value(offer, 'id')} "
        f"(machine {_value(offer, 'machine_id')})"
    )
    return _format_details(offer, heading, download_cost, upload_cost)


def format_instance_info(instance: dict, machine_lookup: bool = False) -> str:
    """Format an instance or machine response in the verbose details layout."""
    download_cost = transfer_cost_per_tb(instance, "inet_down_cost")
    upload_cost = transfer_cost_per_tb(instance, "inet_up_cost")
    if machine_lookup:
        heading = f"Machine {_value(instance, 'machine_id')}"
    else:
        heading = (
            f"Instance {_value(instance, 'id')} "
            f"(machine {_value(instance, 'machine_id')})"
        )
    return _format_details(
        instance,
        heading,
        download_cost,
        upload_cost,
        machine_lookup=machine_lookup,
    )
