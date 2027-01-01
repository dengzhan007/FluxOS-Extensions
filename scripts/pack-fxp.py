#!/usr/bin/env python3
"""Package an aarch64 libretro core (and optional platform overlays) into a FluxOS .fxp archive."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import struct
import subprocess
import sys
import zipfile
from pathlib import Path

EM_AARCH64 = 183
MAX_ALLOWED_GLIBC = (2, 38)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_aarch64_elf(so_path: Path) -> None:
    data = so_path.read_bytes()
    if len(data) < 20:
        raise ValueError(f"{so_path}: file too small to be ELF")
    if data[0:4] != b"\x7fELF":
        raise ValueError(f"{so_path}: not an ELF binary")
    if data[4] != 2:
        raise ValueError(f"{so_path}: expected ELFCLASS64 (2), got {data[4]}")
    if data[5] != 1:
        raise ValueError(f"{so_path}: expected little-endian ELF (1), got {data[5]}")
    (e_machine,) = struct.unpack("<H", data[18:20])
    if e_machine != EM_AARCH64:
        raise ValueError(
            f"{so_path}: expected EM_AARCH64 ({EM_AARCH64}), got e_machine={e_machine}"
        )


def detect_max_glibc(so_path: Path) -> tuple[int, int] | None:
    for tool in ("aarch64-linux-gnu-objdump", "objdump", "readelf"):
        cmd = (
            [tool, "-T", str(so_path)]
            if "objdump" in tool
            else [tool, "-V", str(so_path)]
        )
        try:
            res = subprocess.run(cmd, capture_output=True, text=True, check=False)
        except FileNotFoundError:
            continue
        if res.returncode != 0:
            continue
        versions = [
            (int(m.group(1)), int(m.group(2)))
            for m in re.finditer(r"GLIBC_(\d+)\.(\d+)", res.stdout)
        ]
        if versions:
            return max(versions)
        return None
    return None


def main() -> int:
    ap = argparse.ArgumentParser(description="Build a FluxOS .fxp extension package")
    ap.add_argument("--meta", required=True, type=Path, help="Path to cores/<name>/meta.json")
    ap.add_argument("--so", required=True, type=Path, help="Path to compiled *_libretro.so")
    ap.add_argument("--out-dir", required=True, type=Path, help="Output directory (e.g. dist)")
    ap.add_argument("--version", default="", help="Override package version")
    ap.add_argument("--upstream-commit", default="", help="Resolved upstream git commit SHA")
    ap.add_argument(
        "--extra",
        action="append",
        default=[],
        help="Extra file mapping src_path:dest_rel (e.g. platforms/easyrpg.toml:platforms.d/easyrpg.toml)",
    )
    args = ap.parse_args()

    meta = json.loads(args.meta.read_text(encoding="utf-8"))
    pack_id: str = meta["id"]
    name: str = meta["name"]
    version: str = args.version.strip() or meta.get("version", "1.0.0")
    kind: str = meta.get("kind", "core")
    description: str = meta.get("description", "")
    core_filename: str = meta["core_filename"]

    so_path: Path = args.so
    if not so_path.is_file():
        print(f"ERROR: core binary not found: {so_path}", file=sys.stderr)
        return 1

    verify_aarch64_elf(so_path)
    max_glibc = detect_max_glibc(so_path)
    glibc_str = f"{max_glibc[0]}.{max_glibc[1]}" if max_glibc else "unknown"
    print(f"[pack-fxp] {core_filename}: ELF64 aarch64 OK, max GLIBC={glibc_str}")
    if max_glibc and max_glibc > MAX_ALLOWED_GLIBC:
        print(
            f"ERROR: {core_filename} requires GLIBC_{glibc_str} > "
            f"{MAX_ALLOWED_GLIBC[0]}.{MAX_ALLOWED_GLIBC[1]} (unsafe for FluxOS)",
            file=sys.stderr,
        )
        return 1

    payloads: list[tuple[Path, str, str, bool]] = [
        (so_path, f"payload/{core_filename}", f"Cores/{core_filename}", False)
    ]

    for extra_spec in meta.get("extra_files", []):
        src_p = Path(extra_spec["src"])
        dest_rel = extra_spec["dest"]
        no_ov = bool(extra_spec.get("no_overwrite", False))
        if not src_p.is_file():
            print(f"ERROR: extra file not found: {src_p}", file=sys.stderr)
            return 1
        payloads.append((src_p, f"payload/{src_p.name}", dest_rel, no_ov))

    for raw in args.extra:
        if ":" not in raw:
            print(f"ERROR: invalid --extra format (expected src:dest): {raw}", file=sys.stderr)
            return 1
        src_str, dest_rel = raw.split(":", 1)
        src_p = Path(src_str)
        if not src_p.is_file():
            print(f"ERROR: extra file not found: {src_p}", file=sys.stderr)
            return 1
        payloads.append((src_p, f"payload/{src_p.name}", dest_rel, False))

    manifest_files = []
    for src_p, arc_src, dest_rel, no_ov in payloads:
        manifest_files.append(
            {
                "src": arc_src,
                "dest": dest_rel,
                "size": src_p.stat().st_size,
                "sha256": sha256_file(src_p),
                "no_overwrite": no_ov,
            }
        )

    manifest = {
        "schema_version": 1,
        "id": pack_id,
        "name": name,
        "version": version,
        "kind": kind,
        "description": description,
        "files": manifest_files,
    }

    args.out_dir.mkdir(parents=True, exist_ok=True)
    fxp_filename = f"fluxos-{pack_id}-v{version}-aarch64.fxp"
    fxp_path = args.out_dir / fxp_filename

    with zipfile.ZipFile(fxp_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        zf.writestr("pack.json", json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
        for src_p, arc_src, _, _ in payloads:
            zf.write(src_p, arcname=arc_src)

    fxp_size = fxp_path.stat().st_size
    fxp_sha = sha256_file(fxp_path)
    catalog_entry = {
        "id": pack_id,
        "name": name,
        "version": version,
        "kind": kind,
        "description": description,
        "platforms": meta.get("platforms", []),
        "core_filename": core_filename,
        "upstream_repo": meta.get("upstream_repo", ""),
        "upstream_commit": args.upstream_commit,
        "glibc_max": glibc_str,
        "fxp_filename": fxp_filename,
        "fxp_size": fxp_size,
        "fxp_sha256": fxp_sha,
    }
    meta_out = args.out_dir / f"{pack_id}.catalog.json"
    meta_out.write_text(json.dumps(catalog_entry, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    print(f"[pack-fxp] Built {fxp_path} ({fxp_size} bytes, sha256={fxp_sha[:12]}...)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
