#!/usr/bin/env python3
"""Verify two app versions keep the same certificate-based identity in both directions."""
import argparse
from signing import requirement, check_update

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("old_app")
parser.add_argument("new_app")
args = parser.parse_args()
old, new = requirement(args.old_app), requirement(args.new_app)
if "cdhash " in old or "cdhash " in new:
    raise SystemExit("Ad hoc identity detected; privacy grants cannot reliably survive this update.")
check_update(old, args.new_app)
check_update(new, args.old_app)
print("Both versions satisfy each other's designated requirement.")
