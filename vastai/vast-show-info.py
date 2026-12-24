#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["vastai==1.15.0"]
# ///

"""Show Vast.ai instance or machine details in the offer verbose format."""

import argparse
import sys

from vast_info import format_instance_info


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

    print(format_instance_info(instance, machine_lookup=machine_lookup))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
