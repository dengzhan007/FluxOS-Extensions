#!/usr/bin/env python3
"""Aggregate per-core *.catalog.json files into dist/catalog.json."""

from __future__ import annotations

import argparse
import datetime as dt
import json
from pathlib import Path


def main() -> int:
    ap = argparse.ArgumentParser(description="Build FluxOS-Extensions catalog.json")
    ap.add_argument("--dist-dir", required=True, type=Path, help="Directory containing *.catalog.json")
    ap.add_argument("--out", required=True, type=Path, help="Output catalog.json path")
    ap.add_argument(
        "--release-base-url",
        default="",
        help="Optional base URL prefix for download_url (e.g. https://github.com/dengzhan007/FluxOS-Extensions/releases/latest/download)",
    )
    args = ap.parse_args()

    entries = []
    for p in sorted(args.dist_dir.rglob("*.catalog.json")):
        item = json.loads(p.read_text(encoding="utf-8"))
        if args.release_base_url:
            base = args.release_base_url.rstrip("/")
            item["download_url"] = f"{base}/{item['fxp_filename']}"
        entries.append(item)

    entries.sort(key=lambda x: x.get("id", ""))
    catalog = {
        "schema_version": 1,
        "target": "pocket-ais-aarch64",
        "generated_at": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "packages": entries,
    }

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"[build-catalog] Wrote {args.out} with {len(entries)} packages")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
