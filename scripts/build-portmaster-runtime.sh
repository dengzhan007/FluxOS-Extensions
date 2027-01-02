#!/usr/bin/env bash
# Build a standalone Pocket AIS (RK3562 / aarch64) PortMaster runtime squashfs
# and package it as a FluxOS .fxp extension (Mods/portmaster-runtime/runtime.sqfs).
#
# Zero eMMC dependency: provides an Ubuntu 22.04 arm64 minimal userland with
# Weston (kiosk-shell + DRM backend), seatd, Mali-G52 Bifrost EGL/GLES/Wayland,
# Python 3, SDL2 (+ image/ttf/mixer), ALSA, bash/curl/unzip/squashfs-tools, and
# ROCKNIX-compatible /etc/os-release so PortMaster runs directly from TF card.

set -euo pipefail

OUT_DIR="${1:-$PWD/dist}"
VERSION="${PM_RUNTIME_VERSION:-1.0.0}"
PACK_ID="portmaster-runtime"
FXP_NAME="fluxos-${PACK_ID}-v${VERSION}.fxp"

LIBMALI_NAME="libmali-bifrost-g52-g29p1.so"
LIBMALI_URL="https://raw.githubusercontent.com/llj503/dArkOS4RK3562/main/rootfs/usr/lib/aarch64-linux-gnu/${LIBMALI_NAME}"
LIBMALI_SHA256="605e3a5caf1be62bb48d97b1168434257355d56db5e3be9b515cfa742c173118"

WORK="$(mktemp -d /tmp/pm-runtime-build.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

STAGE="$WORK/rootfs"
DEBS="$WORK/debs"
mkdir -p "$STAGE" "$DEBS" "$OUT_DIR"

echo "[pm-runtime] 1/5 Fetching verified Mali-G52 Bifrost userspace binary..."
MALI_FILE="$WORK/$LIBMALI_NAME"
curl -fsSL --retry 3 --retry-delay 2 -o "$MALI_FILE" "$LIBMALI_URL"
GOT_SHA="$(sha256sum "$MALI_FILE" | cut -d' ' -f1)"
if [[ "$GOT_SHA" != "$LIBMALI_SHA256" ]]; then
  echo "[pm-runtime] ERROR: Mali SHA-256 mismatch: got $GOT_SHA" >&2
  exit 1
fi

echo "[pm-runtime] 2/5 Configuring Ubuntu 22.04 arm64 apt sources & resolving dependency closure..."
APT_ROOT="$WORK/apt"
mkdir -p "$APT_ROOT/etc/apt/sources.list.d" "$APT_ROOT/var/lib/apt/lists/partial" \
         "$APT_ROOT/var/cache/apt/archives/partial" "$APT_ROOT/var/lib/dpkg"
: > "$APT_ROOT/var/lib/dpkg/status"

cat > "$APT_ROOT/etc/apt/sources.list" <<'EOF'
deb [arch=arm64] http://ports.ubuntu.com/ubuntu-ports jammy main restricted universe multiverse
deb [arch=arm64] http://ports.ubuntu.com/ubuntu-ports jammy-updates main restricted universe multiverse
deb [arch=arm64] http://ports.ubuntu.com/ubuntu-ports jammy-security main restricted universe multiverse
EOF

APT_OPTS=(
  -o "APT::Architecture=arm64"
  -o "APT::Architectures::=arm64"
  -o "Dir::Etc=$APT_ROOT/etc/apt"
  -o "Dir::Etc::sourcelist=$APT_ROOT/etc/apt/sources.list"
  -o "Dir::Etc::sourceparts=$APT_ROOT/etc/apt/sources.list.d"
  -o "Dir::Etc::trusted=/etc/apt/trusted.gpg"
  -o "Dir::Etc::trustedparts=/etc/apt/trusted.gpg.d"
  -o "Dir::State=$APT_ROOT/var/lib/apt"
  -o "Dir::State::status=$APT_ROOT/var/lib/dpkg/status"
  -o "Dir::Cache=$APT_ROOT/var/cache/apt"
  -o "Acquire::Languages=none"
)

apt-get "${APT_OPTS[@]}" update -qq

python3 - "$APT_ROOT" "$DEBS" <<'PYEOF'
import os
import re
import subprocess
import sys
from pathlib import Path

apt_root = Path(sys.argv[1])
debs_dir = Path(sys.argv[2])

SEEDS = [
    # Base libc & shell/POSIX tools required by PortMaster scripts
    "libc6", "libgcc-s1", "libstdc++6", "zlib1g",
    "bash", "dash", "coreutils", "findutils", "grep", "sed", "gawk",
    "tar", "gzip", "xz-utils", "bzip2", "unzip", "zip", "patch", "file",
    "curl", "ca-certificates", "procps", "psmisc", "util-linux", "kbd",
    "rsync", "squashfs-tools",
    # Python 3 for PortMaster pugwash GUI & harbourmaster
    "python3-minimal", "python3.10", "libpython3.10", "libpython3.10-stdlib",
    "python3-distutils", "python3-pkg-resources",
    # SDL2 + Audio + Image/Font stack
    "libsdl2-2.0-0", "libsdl2-image-2.0-0", "libsdl2-ttf-2.0-0", "libsdl2-mixer-2.0-0",
    "libasound2", "alsa-utils", "libopenal1",
    # Wayland compositor (Weston kiosk-shell + seatd)
    "weston", "seatd", "libseat1", "libinput10", "libdrm2", "libgbm1",
    "libwayland-client0", "libwayland-server0", "libwayland-cursor0", "libwayland-egl1",
    "libxkbcommon0", "xkb-data", "libpixman-1-0", "libcairo2", "libpango-1.0-0", "libpangocairo-1.0-0",
    "libudev1", "libevdev2",
]

# Exclude Mesa GL/EGL/Vulkan/X11/Qt/GTK/systemd/docs bloat (libmali owns EGL/GLES/GBM)
PRUNE_EXACT = {
    "libegl-mesa0", "libegl1", "libgles2", "libgles1", "libgl1", "libglx0",
    "libgl1-mesa-dri", "libglapi-mesa", "libglx-mesa0", "libvulkan1",
    "mesa-vulkan-drivers", "mesa-va-drivers", "mesa-vdpau-drivers",
    "systemd", "systemd-sysv", "udev", "dbus", "dbus-user-session",
    "perl", "perl-modules-5.34", "debconf", "dpkg", "apt", "tzdata",
    "man-db", "groff-base", "gcc-12-base",
}
PRUNE_PREFIXES = (
    "libllvm", "libz3-", "libqt5", "libqt6", "libgtk", "mesa-",
    "libvulkan", "xserver-", "x11-", "libx11-doc", "fonts-dejavu-extra",
    "libpulse", "pulseaudio", "pipewire", "gstreamer", "libgstreamer",
)

def is_pruned(pkg: str) -> bool:
    if pkg in PRUNE_EXACT:
        return True
    return any(pkg.startswith(p) for p in PRUNE_PREFIXES)

# Parse downloaded Packages files from APT lists
lists_dir = apt_root / "var/lib/apt/lists"
pkg_meta = {}
provides_map = {}

for pfile in sorted(lists_dir.glob("*_Packages")):
    cur = {}
    with pfile.open("r", encoding="utf-8", errors="replace") as f:
        for line in f:
            if line == "\n":
                name = cur.get("Package")
                if name and name not in pkg_meta:
                    pkg_meta[name] = cur
                    for prov in cur.get("Provides", "").split(","):
                        pname = prov.strip().split()[0] if prov.strip() else ""
                        if pname and pname not in provides_map:
                            provides_map[pname] = name
                cur = {}
            elif not line.startswith(" ") and ":" in line:
                k, v = line.split(":", 1)
                cur[k.strip()] = v.strip()

def resolve_alt(alt_group: str):
    for alt in alt_group.split("|"):
        name = alt.strip().split()[0].split(":")[0]
        if not name or is_pruned(name):
            continue
        if name in pkg_meta:
            return name
        if name in provides_map and not is_pruned(provides_map[name]):
            return provides_map[name]
    return None

selected = set()
queue = list(SEEDS)
while queue:
    pkg = queue.pop(0)
    if pkg in selected or is_pruned(pkg):
        continue
    if pkg not in pkg_meta:
        if pkg in provides_map and not is_pruned(provides_map[pkg]):
            pkg = provides_map[pkg]
        else:
            print(f"[pm-runtime] Note: skipping unavailable package {pkg}")
            continue
    selected.add(pkg)
    for field in ("Pre-Depends", "Depends"):
        raw = pkg_meta[pkg].get(field, "")
        if not raw:
            continue
        for group in raw.split(","):
            chosen = resolve_alt(group)
            if chosen and chosen not in selected:
                queue.append(chosen)

pkg_list = sorted(selected)
print(f"[pm-runtime] Resolved {len(pkg_list)} arm64 packages")

apt_opts = [
    "-o", "APT::Architecture=arm64",
    "-o", "APT::Architectures::=arm64",
    "-o", f"Dir::Etc={apt_root}/etc/apt",
    "-o", f"Dir::Etc::sourcelist={apt_root}/etc/apt/sources.list",
    "-o", f"Dir::Etc::sourceparts={apt_root}/etc/apt/sources.list.d",
    "-o", "Dir::Etc::trusted=/etc/apt/trusted.gpg",
    "-o", "Dir::Etc::trustedparts=/etc/apt/trusted.gpg.d",
    "-o", f"Dir::State={apt_root}/var/lib/apt",
    "-o", f"Dir::State::status={apt_root}/var/lib/dpkg/status",
    "-o", f"Dir::Cache={apt_root}/var/cache/apt",
]

# Download in batches of 40
for i in range(0, len(pkg_list), 40):
    batch = [f"{p}:arm64" for p in pkg_list[i:i + 40]]
    subprocess.run(["apt-get", *apt_opts, "download", *batch], cwd=debs_dir, check=True)
PYEOF

echo "[pm-runtime] 3/5 Extracting arm64 packages & wiring Mali-G52 + ROCKNIX layout..."
for deb in "$DEBS"/*.deb; do
  dpkg-deb -x "$deb" "$STAGE"
done

# Ensure merged-usr / standard FHS symlinks and directories
mkdir -p "$STAGE/dev" "$STAGE/proc" "$STAGE/sys" "$STAGE/run" "$STAGE/tmp" \
         "$STAGE/storage" "$STAGE/etc/ssl/certs" "$STAGE/usr/local/bin" \
         "$STAGE/usr/lib/aarch64-linux-gnu"

# Ensure /bin/sh, /bin/bash, /usr/bin/python3, /lib/ld-linux-aarch64.so.1
if [[ -e "$STAGE/usr/bin/bash" && ! -e "$STAGE/bin/bash" ]]; then
  mkdir -p "$STAGE/bin"
  ln -sf /usr/bin/bash "$STAGE/bin/bash"
fi
if [[ -e "$STAGE/usr/bin/dash" && ! -e "$STAGE/bin/sh" ]]; then
  mkdir -p "$STAGE/bin"
  ln -sf /usr/bin/dash "$STAGE/bin/sh"
elif [[ ! -e "$STAGE/bin/sh" ]]; then
  mkdir -p "$STAGE/bin"
  ln -sf /bin/bash "$STAGE/bin/sh"
fi
if [[ -e "$STAGE/usr/bin/python3.10" && ! -e "$STAGE/usr/bin/python3" ]]; then
  ln -sf python3.10 "$STAGE/usr/bin/python3"
fi
if [[ -e "$STAGE/usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1" ]]; then
  mkdir -p "$STAGE/lib"
  ln -sf /usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1 "$STAGE/lib/ld-linux-aarch64.so.1"
fi

# Strip any Mesa EGL/GLES/GL/GBM libs that slipped in, then install verified Mali-G52
MLIB="$STAGE/usr/lib/aarch64-linux-gnu"
rm -f "$MLIB"/libEGL* "$MLIB"/libGLES* "$MLIB"/libGL.so* "$MLIB"/libGLX* "$MLIB"/libgbm.so*
install -m 0644 "$MALI_FILE" "$MLIB/$LIBMALI_NAME"
ln -sf "$LIBMALI_NAME" "$MLIB/libMali.so"
ln -sf "$LIBMALI_NAME" "$MLIB/libmali.so"
ln -sf "$LIBMALI_NAME" "$MLIB/libmali.so.1"
for sym in \
  libEGL.so libEGL.so.1 libEGL.so.1.1.0 \
  libGLES_CM.so libGLES_CM.so.1 \
  libGLESv1_CM.so libGLESv1_CM.so.1 libGLESv1_CM.so.1.1.0 \
  libGLESv2.so libGLESv2.so.2 libGLESv2.so.2.0.0 libGLESv2.so.2.1.0 \
  libGLESv3.so libGLESv3.so.3 \
  libgbm.so libgbm.so.1 libgbm.so.1.0.0; do
  ln -sf "$LIBMALI_NAME" "$MLIB/$sym"
done

# Expose top-level /usr/lib symlinks expected by flux-wayland-run.sh and PortMaster
for sym in libmali.so libmali.so.1 libEGL.so libEGL.so.1 libGLESv2.so libGLESv2.so.2 libgbm.so libgbm.so.1 \
           libSDL2-2.0.so.0 libSDL2_image-2.0.so.0 libSDL2_ttf-2.0.so.0 libSDL2_mixer-2.0.so.0; do
  if [[ -e "$MLIB/$sym" ]]; then
    ln -sf "aarch64-linux-gnu/$sym" "$STAGE/usr/lib/$sym"
  fi
done
ln -sf "aarch64-linux-gnu/$LIBMALI_NAME" "$STAGE/usr/lib/libmali-bifrost-g52-g24p0-wayland-aarch64.so"

# PortMaster /roms symlink -> /storage/roms
ln -sfn /storage/roms "$STAGE/roms"

# ROCKNIX-compatible /etc/os-release (eliminates "Your OS is not supported by PortMaster")
cat > "$STAGE/etc/os-release" <<'EOF'
NAME="ROCKNIX"
ID=rocknix
OS_NAME="ROCKNIX"
OS_VERSION="FluxOS-PortMaster-Runtime"
GIT_ORGANIZATION="ROCKNIX"
HOME_URL="https://rocknix.org"
HW_DEVICE="RK3562"
HW_ARCH="aarch64"
HW_CPU="Rockchip RK3562"
EOF

# Basic NSS, CA certs, ld.so.conf
cat > "$STAGE/etc/nsswitch.conf" <<'EOF'
passwd: files
group: files
hosts: files dns
EOF
if [[ -f /etc/ssl/certs/ca-certificates.crt ]]; then
  install -m 0644 /etc/ssl/certs/ca-certificates.crt "$STAGE/etc/ssl/certs/ca-certificates.crt"
fi
mkdir -p "$STAGE/etc/ld.so.conf.d"
cat > "$STAGE/etc/ld.so.conf" <<'EOF'
/usr/lib/aarch64-linux-gnu
/usr/lib
/lib/aarch64-linux-gnu
/lib
EOF

# Strip docs/man/locales/headers to keep squashfs lean (< 120 MiB)
rm -rf "$STAGE/usr/share/doc" "$STAGE/usr/share/man" "$STAGE/usr/share/info" \
       "$STAGE/usr/share/lintian" "$STAGE/usr/share/locale" "$STAGE/usr/include" \
       "$STAGE/var/cache" "$STAGE/var/lib/apt" "$STAGE/var/lib/dpkg"
find "$STAGE" -name '*.a' -delete 2>/dev/null || true
find "$STAGE" -type d -name '__pycache__' -exec rm -rf {} + 2>/dev/null || true

echo "[pm-runtime] 4/5 Packing runtime.sqfs (gzip squashfs)..."
SQFS_PATH="$WORK/runtime.sqfs"
mksquashfs "$STAGE" "$SQFS_PATH" \
  -comp gzip -b 131072 -noappend -all-root -no-exports -no-xattrs -quiet

SQFS_SIZE="$(stat -c%s "$SQFS_PATH")"
echo "[pm-runtime] Built runtime.sqfs: $((SQFS_SIZE / 1024 / 1024)) MiB ($SQFS_SIZE bytes)"
if (( SQFS_SIZE > 240 * 1024 * 1024 )); then
  echo "[pm-runtime] ERROR: runtime.sqfs exceeds 240 MiB safety margin for 256 MiB .fxp limit!" >&2
  exit 1
fi

echo "[pm-runtime] 5/5 Packaging ${FXP_NAME} & ${PACK_ID}.catalog.json..."
python3 - "$SQFS_PATH" "$OUT_DIR" "$PACK_ID" "$VERSION" "$FXP_NAME" <<'PYEOF'
import hashlib
import json
import sys
import zipfile
from pathlib import Path

sqfs_path = Path(sys.argv[1])
out_dir = Path(sys.argv[2])
pack_id = sys.argv[3]
version = sys.argv[4]
fxp_name = sys.argv[5]

def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

sqfs_sha = sha256_file(sqfs_path)
sqfs_size = sqfs_path.stat().st_size

name = "PortMaster 独立运行时 (免 eMMC)"
description = (
    "Pocket AIS (aarch64) 独立 PortMaster 运行环境（含 Weston、seatd、Mali-G52、"
    "Python 3、SDL2 与常用工具，预置 ROCKNIX 识别），安装至 TF 卡 Mods/portmaster-runtime/runtime.sqfs，"
    "无需依赖内置 eMMC 原厂系统。"
)

manifest = {
    "schema_version": 1,
    "id": pack_id,
    "name": name,
    "version": version,
    "kind": "platform",
    "description": description,
    "files": [
        {
            "src": "payload/runtime.sqfs",
            "dest": "Mods/portmaster-runtime/runtime.sqfs",
            "size": sqfs_size,
            "sha256": sqfs_sha,
            "no_overwrite": False,
        }
    ],
}

fxp_path = out_dir / fxp_name
# Use ZIP_STORED for runtime.sqfs (already gzip-compressed squashfs) so handheld unpack is instant.
with zipfile.ZipFile(fxp_path, "w") as zf:
    zf.writestr("pack.json", json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", compress_type=zipfile.ZIP_DEFLATED)
    zf.write(sqfs_path, arcname="payload/runtime.sqfs", compress_type=zipfile.ZIP_STORED)

fxp_size = fxp_path.stat().st_size
fxp_sha = sha256_file(fxp_path)

catalog_entry = {
    "id": pack_id,
    "name": name,
    "version": version,
    "kind": "platform",
    "description": description,
    "fxp_filename": fxp_name,
    "size": fxp_size,
    "sha256": fxp_sha,
    "platforms": ["ports"],
}
cat_path = out_dir / f"{pack_id}.catalog.json"
cat_path.write_text(json.dumps(catalog_entry, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"[pm-runtime] Packaged {fxp_path.name} ({fxp_size / 1024 / 1024:.1f} MiB, sha256={fxp_sha[:12]}...)")
PYEOF
