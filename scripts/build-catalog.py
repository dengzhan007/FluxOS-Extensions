#!/usr/bin/env python3
"""Aggregate per-core *.catalog.json files into dist/catalog.json, with optional incremental merge."""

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
        "--merge-from",
        type=Path,
        default=None,
        help="Optional existing catalog.json to preserve unmodified packages during single-core/partial updates",
    )
    ap.add_argument(
        "--cores-metadata",
        type=Path,
        default=None,
        help="Optional cores/cores.json path to refresh bilingual name/description/platforms on merged entries",
    )
    ap.add_argument(
        "--release-base-url",
        default="",
        help="Optional base URL prefix for download_url (e.g. https://github.com/dengzhan007/FluxOS-Extensions/releases/latest/download)",
    )
    args = ap.parse_args()

    by_id: dict[str, dict] = {}
    preserved = 0
    if args.merge_from and args.merge_from.is_file():
        try:
            existing = json.loads(args.merge_from.read_text(encoding="utf-8"))
            for pkg in existing.get("packages", []):
                pkg_id = pkg.get("id")
                if pkg_id:
                    by_id[pkg_id] = pkg
                    preserved += 1
        except Exception as exc:
            print(f"[build-catalog] Warning: failed to parse merge-from {args.merge_from}: {exc}")

    updated = 0
    if args.dist_dir.is_dir():
        for p in sorted(args.dist_dir.rglob("*.catalog.json")):
            item = json.loads(p.read_text(encoding="utf-8"))
            if args.release_base_url:
                base = args.release_base_url.rstrip("/")
                item["download_url"] = f"{base}/{item['fxp_filename']}"
            pkg_id = item.get("id") or p.stem
            by_id[pkg_id] = item
            updated += 1

    refreshed = 0
    if args.cores_metadata and args.cores_metadata.is_file():
        cores_meta = json.loads(args.cores_metadata.read_text(encoding="utf-8"))
        meta_by_id = {
            v["id"]: v
            for v in cores_meta.values()
            if isinstance(v, dict) and v.get("id")
        }
        for pkg_id, item in by_id.items():
            meta = meta_by_id.get(pkg_id)
            if not meta:
                continue
            for field in ("name", "name_en", "description", "description_en", "platforms"):
                if field in meta:
                    item[field] = meta[field]
            refreshed += 1

    entries = sorted(by_id.values(), key=lambda x: x.get("id", ""))
    catalog = {
        "schema_version": 1,
        "target": "pocket-ais-aarch64",
        "generated_at": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "packages": entries,
    }

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(
        f"[build-catalog] Wrote {args.out} with {len(entries)} packages "
        f"(preserved={preserved}, updated={updated}, refreshed={refreshed})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
