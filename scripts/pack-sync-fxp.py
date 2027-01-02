#!/usr/bin/env python3
"""Package FluxOS sync extension directories (extensions/sync-*/) into .fxp archives
and per-package *.catalog.json descriptors compatible with scripts/build-catalog.py.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import zipfile
from pathlib import Path


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def pack_one(ext_dir: Path, out_dir: Path) -> None:
    meta_path = ext_dir / "meta.json"
    if not meta_path.is_file():
        raise FileNotFoundError(f"missing {meta_path}")
    meta = json.loads(meta_path.read_text(encoding="utf-8"))

    pack_id = meta["id"]
    name = meta["name"]
    version = meta["version"]
    description = meta.get("description", "")
    sync_provider = meta["sync_provider"]

    fxp_filename = f"fluxos-{pack_id}-v{version}.fxp"
    out_dir.mkdir(parents=True, exist_ok=True)
    fxp_path = out_dir / fxp_filename

    file_entries = []
    payload_files: list[tuple[str, Path]] = []

    for rel_spec in meta.get("files", []):
        src_rel = rel_spec["src"]
        dest_rel = rel_spec["dest"]
        no_overwrite = bool(rel_spec.get("no_overwrite", False))
        local_file = ext_dir / src_rel
        if not local_file.is_file():
            raise FileNotFoundError(f"missing payload file {local_file}")
        archive_src = f"payload/{src_rel}"
        file_entries.append(
            {
                "src": archive_src,
                "dest": dest_rel,
                "size": local_file.stat().st_size,
                "sha256": sha256_file(local_file),
                "no_overwrite": no_overwrite,
            }
        )
        payload_files.append((archive_src, local_file))

    manifest = {
        "schema_version": 1,
        "id": pack_id,
        "name": name,
        "version": version,
        "kind": "sync",
        "description": description,
        "sync_provider": sync_provider,
        "files": file_entries,
    }

    with zipfile.ZipFile(fxp_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("pack.json", json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
        for archive_src, local_file in payload_files:
            zf.write(local_file, arcname=archive_src)

    catalog_entry = {
        "id": pack_id,
        "name": name,
        "version": version,
        "kind": "sync",
        "description": description,
        "fxp_filename": fxp_filename,
        "size": fxp_path.stat().st_size,
        "sha256": sha256_file(fxp_path),
        "platforms": sync_provider.get("platforms", []),
        "driver": sync_provider.get("driver", ""),
    }
    cat_path = out_dir / f"{pack_id}.catalog.json"
    cat_path.write_text(json.dumps(catalog_entry, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"[pack-sync-fxp] Built {fxp_path.name} ({catalog_entry['size']} bytes)")


def main() -> int:
    ap = argparse.ArgumentParser(description="Package FluxOS sync .fxp extensions")
    ap.add_argument("--extensions-dir", default="extensions", type=Path)
    ap.add_argument("--out-dir", default="dist", type=Path)
    args = ap.parse_args()

    if not args.extensions_dir.is_dir():
        print(f"[pack-sync-fxp] No directory at {args.extensions_dir}, skipping")
        return 0

    count = 0
    for ext_dir in sorted(args.extensions_dir.iterdir()):
        if ext_dir.is_dir() and (ext_dir / "meta.json").is_file():
            pack_one(ext_dir, args.out_dir)
            count += 1
    print(f"[pack-sync-fxp] Packaged {count} sync extension(s)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
