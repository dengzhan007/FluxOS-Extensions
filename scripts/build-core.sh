#!/usr/bin/env bash
set -euo pipefail

CORE_KEY="${1:?usage: build-core.sh <core_key> [out_dir]}"
OUT_DIR="${2:-dist}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${WORK_DIR:-/tmp/fluxos-ext-build/${CORE_KEY}}"
NPROC="$(nproc)"

mkdir -p "$WORK_DIR" "$OUT_DIR"

META_JSON="$WORK_DIR/meta.json"
python3 - "$REPO_ROOT/cores/cores.json" "$CORE_KEY" "$META_JSON" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
key = sys.argv[2]
if key not in data:
    raise SystemExit(f"Unknown core key: {key}")
with open(sys.argv[3], "w", encoding="utf-8") as f:
    json.dump(data[key], f, ensure_ascii=False, indent=2)
PY

UPSTREAM_REPO="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["upstream_repo"])' "$META_JSON")"
CORE_FILENAME="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["core_filename"])' "$META_JSON")"

PREFIX="$WORK_DIR/arm64-prefix"
mkdir -p "$PREFIX/include" "$PREFIX/lib/pkgconfig"

TOOLCHAIN="$WORK_DIR/aarch64-toolchain.cmake"
cat > "$TOOLCHAIN" <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER aarch64-linux-gnu-gcc)
set(CMAKE_CXX_COMPILER aarch64-linux-gnu-g++)
set(CMAKE_AR aarch64-linux-gnu-ar)
set(CMAKE_STRIP aarch64-linux-gnu-strip)
set(CMAKE_C_FLAGS_INIT "-O3 -march=armv8-a -mcpu=cortex-a53")
set(CMAKE_CXX_FLAGS_INIT "-O3 -march=armv8-a -mcpu=cortex-a53")
set(CMAKE_FIND_ROOT_PATH /usr/aarch64-linux-gnu /usr/lib/aarch64-linux-gnu ${PREFIX})
set(CMAKE_INCLUDE_PATH /usr/include/aarch64-linux-gnu /usr/include ${PREFIX}/include)
set(CMAKE_LIBRARY_PATH /usr/lib/aarch64-linux-gnu ${PREFIX}/lib)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)
EOF

SRC_DIR="$WORK_DIR/src"
rm -rf "$SRC_DIR"

clone_repo() {
  local recursive="${1:-0}"
  local branch="${2:-}"
  local args=(--depth 1)
  if [[ -n "$branch" ]]; then
    args+=(--branch "$branch")
  fi
  if [[ "$recursive" == "1" ]]; then
    args+=(--recurse-submodules --shallow-submodules)
  fi
  git clone "${args[@]}" "$UPSTREAM_REPO" "$SRC_DIR"
}

BUILT_SO=""

case "$CORE_KEY" in
  melondsds)
    clone_repo 1
    cmake -S "$SRC_DIR" -B "$WORK_DIR/build" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DCMAKE_BUILD_TYPE=Release \
      -DENABLE_JIT=ON \
      -DENABLE_OPENGL=OFF \
      -DENABLE_OGLRENDERER=OFF \
      -DBUILD_TESTING=OFF
    ninja -C "$WORK_DIR/build"
    BUILT_SO="$(find "$WORK_DIR/build" -name "$CORE_FILENAME" -type f | head -n 1)"
    ;;

  mgba)
    clone_repo 0
    cmake -S "$SRC_DIR" -B "$WORK_DIR/build" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DCMAKE_BUILD_TYPE=Release \
      -DBUILD_LIBRETRO=ON \
      -DBUILD_QT=OFF \
      -DBUILD_SDL=OFF \
      -DBUILD_GL=OFF \
      -DBUILD_GLES2=OFF \
      -DBUILD_GLES3=OFF \
      -DBUILD_PYTHON=OFF \
      -DBUILD_SUITE=OFF \
      -DBUILD_PERF=OFF \
      -DUSE_ZLIB=OFF \
      -DUSE_MINIZIP=OFF \
      -DUSE_PNG=OFF \
      -DUSE_LIBZIP=OFF \
      -DUSE_SQLITE3=OFF \
      -DUSE_ELF=OFF \
      -DUSE_FFMPEG=OFF \
      -DUSE_MAGICK=OFF \
      -DUSE_DISCORD_RPC=OFF \
      -DUSE_EDITLINE=OFF \
      -DUSE_DEBUGGERS=OFF \
      -DUSE_GDB_STUB=OFF \
      -DUSE_LZMA=OFF \
      -DUSE_EPOXY=OFF \
      -DUSE_LUA=OFF
    ninja -C "$WORK_DIR/build" mgba_libretro
    BUILT_SO="$(find "$WORK_DIR/build" -name "$CORE_FILENAME" -type f | head -n 1)"
    ;;

  arq_gba)
    clone_repo 1
    cmake -S "$SRC_DIR" -B "$WORK_DIR/build" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DCMAKE_BUILD_TYPE=Release \
      -DZLIB_USE_STATIC_LIBS=ON
    ninja -C "$WORK_DIR/build"
    BUILT_SO="$(find "$WORK_DIR/build" -name "$CORE_FILENAME" -type f | head -n 1)"
    ;;

  gpsp)
    clone_repo 0
    make -C "$SRC_DIR" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix \
      HAVE_DYNAREC=1 \
      CPU_ARCH=arm64 \
      ARCH=arm64
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  dosbox_pure)
    clone_repo 0
    make -C "$SRC_DIR" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      STRIP=aarch64-linux-gnu-strip \
      BUILD=RELEASE
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  fake08)
    clone_repo 1
    make -C "$SRC_DIR/platform/libretro" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix
    BUILT_SO="$SRC_DIR/platform/libretro/$CORE_FILENAME"
    ;;

  easyrpg)
    clone_repo 1

    export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig"
    export PKG_CONFIG_LIBDIR="$PKG_CONFIG_PATH"

    # 1. Build static fmt (-fPIC) into PREFIX
    git clone --depth 1 --branch 10.2.1 https://github.com/fmtlib/fmt.git "$WORK_DIR/fmt"
    cmake -S "$WORK_DIR/fmt" -B "$WORK_DIR/build-fmt" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$PREFIX" \
      -DBUILD_SHARED_LIBS=OFF \
      -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
      -DFMT_TEST=OFF \
      -DFMT_DOC=OFF
    ninja -C "$WORK_DIR/build-fmt" install

    # 2. Build static expat (-fPIC) into PREFIX
    git clone --depth 1 --branch R_2_6_4 https://github.com/libexpat/libexpat.git "$WORK_DIR/libexpat"
    cmake -S "$WORK_DIR/libexpat/expat" -B "$WORK_DIR/build-expat" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$PREFIX" \
      -DBUILD_SHARED_LIBS=OFF \
      -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
      -DEXPAT_BUILD_TOOLS=OFF \
      -DEXPAT_BUILD_EXAMPLES=OFF \
      -DEXPAT_BUILD_TESTS=OFF \
      -DEXPAT_BUILD_DOCS=OFF
    ninja -C "$WORK_DIR/build-expat" install

    # 3. Build static libpng (-fPIC) into PREFIX
    git clone --depth 1 --branch v1.6.44 https://github.com/pnggroup/libpng.git "$WORK_DIR/libpng"
    cmake -S "$WORK_DIR/libpng" -B "$WORK_DIR/build-png" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$PREFIX" \
      -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
      -DPNG_SHARED=OFF \
      -DPNG_STATIC=ON \
      -DPNG_TESTS=OFF \
      -DPNG_TOOLS=OFF \
      -DZLIB_USE_STATIC_LIBS=ON
    ninja -C "$WORK_DIR/build-png" install

    # 4. Build static inih + INIReader (-fPIC) into PREFIX
    git clone --depth 1 --branch r58 https://github.com/benhoyt/inih.git "$WORK_DIR/inih"
    aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53 -fPIC \
      -c "$WORK_DIR/inih/ini.c" -o "$WORK_DIR/inih/ini.o"
    aarch64-linux-gnu-ar rcs "$PREFIX/lib/libinih.a" "$WORK_DIR/inih/ini.o"
    aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53 -fPIC -I"$WORK_DIR/inih" \
      -c "$WORK_DIR/inih/cpp/INIReader.cpp" -o "$WORK_DIR/inih/INIReader.o"
    aarch64-linux-gnu-ar rcs "$PREFIX/lib/libINIReader.a" "$WORK_DIR/inih/INIReader.o"
    cp "$WORK_DIR/inih/ini.h" "$WORK_DIR/inih/cpp/INIReader.h" "$PREFIX/include/"
    cat > "$PREFIX/lib/pkgconfig/inih.pc" <<EOF
prefix=${PREFIX}
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: inih
Description: Simple .INI file parser in C
Version: 58
Libs: -L\${libdir} -linih
Cflags: -I\${includedir}
EOF
    cat > "$PREFIX/lib/pkgconfig/INIReader.pc" <<EOF
prefix=${PREFIX}
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: INIReader
Description: C++ wrapper for inih
Version: 58
Requires: inih
Libs: -L\${libdir} -lINIReader
Cflags: -I\${includedir}
EOF

    # 5. Build static liblcf into PREFIX
    git clone --depth 1 https://github.com/EasyRPG/liblcf.git "$WORK_DIR/liblcf"
    cmake -S "$WORK_DIR/liblcf" -B "$WORK_DIR/build-liblcf" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$PREFIX" \
      -DCMAKE_PREFIX_PATH="$PREFIX" \
      -DBUILD_SHARED_LIBS=OFF \
      -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
      -DLIBLCF_WITH_ICU=OFF \
      -DBUILD_TESTING=OFF \
      -DCMAKE_FIND_LIBRARY_SUFFIXES=".a;.so"
    ninja -C "$WORK_DIR/build-liblcf" install

    # 5b. Build static pixman 0.42.2 (-fPIC, global-dynamic TLS) from source into PREFIX
    # Avoids Ubuntu apt libpixman-1.a initial-exec TLS relocations inside dlopen()'d libretro cores.
    git clone --depth 1 --branch pixman-0.42.2 https://gitlab.freedesktop.org/pixman/pixman.git "$WORK_DIR/pixman"
    MESON_CROSS="$WORK_DIR/aarch64-meson.ini"
    cat > "$MESON_CROSS" <<EOF
[binaries]
c = 'aarch64-linux-gnu-gcc'
ar = 'aarch64-linux-gnu-ar'
strip = 'aarch64-linux-gnu-strip'
pkgconfig = 'pkg-config'

[built-in options]
c_args = ['-O3', '-march=armv8-a', '-mcpu=cortex-a53', '-fPIC', '-ftls-model=global-dynamic']

[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'cortex-a53'
endian = 'little'
EOF
    meson setup "$WORK_DIR/build-pixman" "$WORK_DIR/pixman" \
      --cross-file "$MESON_CROSS" \
      --prefix="$PREFIX" \
      --libdir=lib \
      --buildtype=release \
      --default-library=static \
      -Dtests=disabled \
      -Dgtk=disabled \
      -Dlibpng=disabled \
      -Dopenmp=disabled
    ninja -C "$WORK_DIR/build-pixman" install

    # 5c. Guard null retro_variable.value & audio callback teardown race in EasyRPG libretro glue
    python3 - "$SRC_DIR" <<'PY'
from pathlib import Path
import sys
src = Path(sys.argv[1])

ui_cpp = src / "src/platform/libretro/ui.cpp"
ui_txt = ui_cpp.read_text(encoding="utf-8")
old_ui = 'Player::debug_flag = strcmp(debug.value, "Enabled") == 0;'
new_ui = 'Player::debug_flag = debug.value && strcmp(debug.value, "Enabled") == 0;'
if old_ui in ui_txt:
    ui_cpp.write_text(ui_txt.replace(old_ui, new_ui, 1), encoding="utf-8")

audio_cpp = src / "src/platform/libretro/audio.cpp"
audio_txt = audio_cpp.read_text(encoding="utf-8")
old_cb = "if (!enable_audio)\n\t\treturn;"
new_cb = "if (!enable_audio || !instance || !mutex || !RenderAudioFrames)\n\t\treturn;"
if old_cb in audio_txt:
    audio_txt = audio_txt.replace(old_cb, new_cb, 1)
old_dtor = "LibretroAudio::~LibretroAudio() {\n\tslock_free(mutex);"
new_dtor = "LibretroAudio::~LibretroAudio() {\n\tenable_audio = false;\n\tinstance = nullptr;\n\tslock_free(mutex);"
if old_dtor in audio_txt:
    audio_txt = audio_txt.replace(old_dtor, new_dtor, 1)
audio_cpp.write_text(audio_txt, encoding="utf-8")
PY

    # 6. Build EasyRPG Player libretro core linking all non-base deps statically
    cmake -S "$SRC_DIR" -B "$WORK_DIR/build" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_PREFIX_PATH="$PREFIX" \
      -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
      -DPLAYER_TARGET_PLATFORM=libretro \
      -DPLAYER_BUILD_LIBLCF=OFF \
      -DPLAYER_WITH_FREETYPE=OFF \
      -DPLAYER_WITH_HARFBUZZ=OFF \
      -DPLAYER_WITH_MPG123=OFF \
      -DPLAYER_WITH_OGGVORBIS=OFF \
      -DPLAYER_WITH_OPUS=OFF \
      -DPLAYER_WITH_WILDMIDI=OFF \
      -DPLAYER_WITH_FLUIDSYNTH=OFF \
      -DPLAYER_WITH_FLUIDLITE=OFF \
      -DPLAYER_WITH_XMP=OFF \
      -DPLAYER_WITH_SPEEXDSP=OFF \
      -DPLAYER_WITH_SAMPLERATE=OFF \
      -DPLAYER_WITH_DRWAV=ON \
      -DPLAYER_ENABLE_TESTS=OFF \
      -DZLIB_USE_STATIC_LIBS=ON \
      -DCMAKE_FIND_LIBRARY_SUFFIXES=".a;.so"
    ninja -C "$WORK_DIR/build"
    BUILT_SO="$(find "$WORK_DIR/build" -name "$CORE_FILENAME" -type f | head -n 1)"
    ;;

  scummvm)
    clone_repo 0
    make -C "$SRC_DIR/backends/platform/libretro" -j"$NPROC" \
      CC=aarch64-linux-gnu-gcc \
      CXX=aarch64-linux-gnu-g++ \
      AR="aarch64-linux-gnu-ar cru" \
      RANLIB=aarch64-linux-gnu-ranlib \
      STRIP=aarch64-linux-gnu-strip \
      platform=unix \
      ARCH=aarch64 \
      USE_CLOUD=0
    BUILT_SO="$(find "$SRC_DIR/backends/platform/libretro" -name "$CORE_FILENAME" -type f | head -n 1)"
    ;;

  mupen64plus_next)
    clone_repo 0
    make -C "$SRC_DIR" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AS=aarch64-linux-gnu-as \
      AR=aarch64-linux-gnu-ar \
      platform=unix \
      ARCH=aarch64 \
      WITH_DYNAREC=aarch64 \
      FORCE_GLES3=1 \
      HAVE_NEON=0 \
      HAVE_PARALLEL_RDP=0 \
      HAVE_PARALLEL_RSP=0 \
      HAVE_THR_AL=0 \
      HAVE_LLE=0
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  fbneo)
    clone_repo 0
    make -C "$SRC_DIR/src/burner/libretro" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix \
      ARCH=arm64 \
      USE_CYCLONE=0 \
      USE_X64_DRC=0 \
      USE_SPEEDHACKS=1
    BUILT_SO="$SRC_DIR/src/burner/libretro/$CORE_FILENAME"
    ;;

  ppsspp)
    clone_repo 1
    cmake -S "$SRC_DIR" -B "$WORK_DIR/build" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DCMAKE_BUILD_TYPE=Release \
      -DLIBRETRO=ON \
      -DARM64=ON \
      -DUSING_GLES2=ON \
      -DUSING_EGL=ON \
      -DUSING_X11_VULKAN=OFF \
      -DUSE_WAYLAND_WSI=OFF \
      -DHEADLESS=OFF \
      -DUNITTEST=OFF \
      -DSIMULATOR=OFF \
      -DANDROID=OFF \
      -DUSE_DISCORD=OFF \
      -DUSE_SYSTEM_ZLIB=OFF \
      -DUSE_SYSTEM_LIBZIP=OFF \
      -DUSE_SYSTEM_ZSTD=OFF \
      -DUSE_SYSTEM_SNAPPY=OFF \
      -DUSE_SYSTEM_MINIUPNPC=OFF \
      -DUSE_SYSTEM_FFMPEG=OFF \
      -DUSE_SYSTEM_LIBPNG=OFF
    ninja -C "$WORK_DIR/build" ppsspp_libretro
    BUILT_SO="$(find "$WORK_DIR/build" -name "$CORE_FILENAME" -type f | head -n 1)"
    ;;

  yabasanshiro)
    clone_repo 0 yabasanshiro
    # Upstream Makefile inspects host uname -m/-a under platform=unix (adds x86 -mfpmath=sse on x86_64 runners).
    # Force aarch64 host-arch detection so cross-compilation selects ARM64 flags/dynarec and drops x86 SSE flags.
    for mf in "$SRC_DIR/yabause/src/libretro/Makefile" "$SRC_DIR/yabause/src/libretro/Makefile.common"; do
      if [[ -f "$mf" ]]; then
        sed -i -E \
          -e 's/\$\(shell uname -m\)/aarch64/g' \
          -e 's/`uname -m`/aarch64/g' \
          -e 's/\$\(shell uname -a\)/Linux aarch64 GNU\/Linux/g' \
          -e 's/-mfpmath=sse//g' \
          "$mf"
      fi
    done
    make -C "$SRC_DIR/yabause/src/libretro" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix \
      ARCH=aarch64 \
      FORCE_GLES=1 \
      HAVE_GLES=1 \
      DYNAREC_DEVMIYAX=1
    BUILT_SO="$SRC_DIR/yabause/src/libretro/$CORE_FILENAME"
    ;;

  gambatte)
    clone_repo 0
    make -C "$SRC_DIR" -f Makefile.libretro -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  fceumm)
    clone_repo 0
    make -C "$SRC_DIR" -f Makefile.libretro -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  snes9x2010)
    clone_repo 0
    make -C "$SRC_DIR" -f Makefile.libretro -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  genesis_plus_gx|genesis_plus_gx_wide)
    clone_repo 0
    make -C "$SRC_DIR" -f Makefile.libretro -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  picodrive)
    clone_repo 1
    make -C "$SRC_DIR" -f Makefile.libretro -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix \
      ARCH=aarch64
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  pcsx_rearmed)
    clone_repo 0
    make -C "$SRC_DIR" -f Makefile.libretro -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      AS=aarch64-linux-gnu-as \
      AR=aarch64-linux-gnu-ar \
      platform=unix \
      ARCH=aarch64 \
      DYNAREC=ari64
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  flycast)
    clone_repo 1
    # Disable libcurl requirement for offline libretro core (avoid non-base libcurl.so NEEDED)
    python3 - "$SRC_DIR" <<'PY'
from pathlib import Path
import sys

src = Path(sys.argv[1])
cm = src / "CMakeLists.txt"
txt = cm.read_text(encoding="utf-8")
old = """if((UNIX AND NOT APPLE AND NOT ANDROID) OR NINTENDO_SWITCH)
\tfind_package(CURL REQUIRED)
\ttarget_link_libraries(${PROJECT_NAME} PRIVATE CURL::libcurl)"""
new = """if(((UNIX AND NOT APPLE AND NOT ANDROID) OR NINTENDO_SWITCH) AND NOT LIBRETRO)
\tfind_package(CURL REQUIRED)
\ttarget_link_libraries(${PROJECT_NAME} PRIVATE CURL::libcurl)"""
assert old in txt, "Expected CURL block not found in flycast CMakeLists.txt"
cm.write_text(txt.replace(old, new, 1), encoding="utf-8")

http_cpp = src / "core/oslib/http_client.cpp"
http_cpp.write_text("""#include "build.h"
#include "http_client.h"

namespace http {
void init() {}
void term() {}
int get(const std::string&, std::vector<u8>&, const Headers *, Headers *) { return 500; }
int get(const std::string&, std::vector<u8>&, std::string&) { return 500; }
int post(const std::string&, const std::vector<PostField>&) { return 500; }
int post(const std::string&, const char *, const char *, std::vector<u8>&) { return 500; }
}
""", encoding="utf-8")
PY
    cmake -S "$SRC_DIR" -B "$WORK_DIR/build" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DCMAKE_BUILD_TYPE=Release \
      -DLIBRETRO=ON \
      -DUSE_GLES=ON \
      -DUSE_VULKAN=OFF \
      -DUSE_HOST_LIBZIP=OFF \
      -DUSE_HOST_SDL=OFF \
      -DUSE_OPENMP=OFF \
      -DENABLE_MODEM=OFF \
      -DENABLE_CTWO=OFF \
      -DENABLE_OPENCVCAM=OFF
    ninja -C "$WORK_DIR/build"
    BUILT_SO="$(find "$WORK_DIR/build" -name "$CORE_FILENAME" -type f | head -n 1)"
    ;;

  beetle_pce_fast|beetle_pce|beetle_wswan|beetle_ngp|beetle_supergrafx|beetle_vb|beetle_pcfx|beetle_supafaust)
    clone_repo 0
    # Prevent host x86_64 uname detection from enabling -DARCH_X86 inline asm during aarch64 cross-compile
    for mf in "$SRC_DIR/Makefile" "$SRC_DIR/Makefile.common"; do
      if [[ -f "$mf" ]]; then
        sed -i -E \
          -e 's/\$\(shell uname -m\)/aarch64/g' \
          -e 's/`uname -m`/aarch64/g' \
          -e 's/\$\(shell uname -a\)/Linux aarch64 GNU\/Linux/g' \
          -e 's/`uname -a`/Linux aarch64 GNU\/Linux/g' \
          -e 's/-DARCH_X86//g' \
          "$mf"
      fi
    done
    make -C "$SRC_DIR" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix \
      ARCH=aarch64
    MEDNAFEN_SO="$SRC_DIR/mednafen_${CORE_KEY#beetle_}_libretro.so"
    if [[ ! -f "$SRC_DIR/$CORE_FILENAME" && -f "$MEDNAFEN_SO" ]]; then
      cp "$MEDNAFEN_SO" "$SRC_DIR/$CORE_FILENAME"
    fi
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  fbalpha2012)
    clone_repo 0
    FBA_DIR="$SRC_DIR"
    if [[ -f "$SRC_DIR/svn-current/trunk/makefile.libretro" ]]; then
      FBA_DIR="$SRC_DIR/svn-current/trunk"
    fi
    make -C "$FBA_DIR" -f makefile.libretro -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix \
      ARCH=arm64
    BUILT_SO="$FBA_DIR/$CORE_FILENAME"
    ;;

  mame2003_plus)
    clone_repo 0
    make -C "$SRC_DIR" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix \
      ARCH=arm64
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  handy|a5200|prosystem|opera|neocd|quicknes|tgbdual)
    clone_repo 0
    make -C "$SRC_DIR" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  pokemini|bluemsx)
    clone_repo 0
    make -C "$SRC_DIR" -f Makefile.libretro -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  stella)
    # Pin Stella 6.7.1 (C++17) for Ubuntu 22.04 GCC 11 cross-compiler (7.x requires C++23 <format>)
    clone_repo 0 6.7.1
    STELLA_DIR="$SRC_DIR/src/os/libretro"
    if [[ ! -d "$STELLA_DIR" ]]; then
      STELLA_DIR="$SRC_DIR/src/libretro"
    fi
    make -C "$STELLA_DIR" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix
    BUILT_SO="$STELLA_DIR/$CORE_FILENAME"
    ;;

  swanstation)
    clone_repo 1
    cmake -S "$SRC_DIR" -B "$WORK_DIR/build" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DCMAKE_BUILD_TYPE=Release \
      -DENABLE_VULKAN=OFF \
      -DENABLE_X11=OFF \
      -DENABLE_WAYLAND=OFF \
      -DBUILD_TESTS=OFF
    ninja -C "$WORK_DIR/build"
    BUILT_SO="$(find "$WORK_DIR/build" -name "$CORE_FILENAME" -type f | head -n 1)"
    ;;

  snes9x|nestopia)
    clone_repo 0
    make -C "$SRC_DIR/libretro" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix
    BUILT_SO="$SRC_DIR/libretro/$CORE_FILENAME"
    ;;

  snes9x2005_plus)
    clone_repo 0
    make -C "$SRC_DIR" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      USE_BLARGG_APU=1 \
      platform=unix
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  sameboy)
    # Build host rgbds (rgbasm/rgblink/rgbfix) for SameBoy open-source Boot ROMs
    git clone --depth 1 --branch v0.7.0 https://github.com/gbdev/rgbds.git "$WORK_DIR/rgbds"
    make -C "$WORK_DIR/rgbds" -j"$NPROC"
    export PATH="$WORK_DIR/rgbds:$PATH"
    clone_repo 0
    make -C "$SRC_DIR/libretro" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      AR=aarch64-linux-gnu-ar \
      platform=unix
    BUILT_SO="$SRC_DIR/libretro/$CORE_FILENAME"
    ;;

  parallel_n64)
    clone_repo 0
    make -C "$SRC_DIR" -j"$NPROC" \
      CC="aarch64-linux-gnu-gcc -O3 -march=armv8-a -mcpu=cortex-a53" \
      CXX="aarch64-linux-gnu-g++ -O3 -march=armv8-a -mcpu=cortex-a53" \
      AS=aarch64-linux-gnu-as \
      AR=aarch64-linux-gnu-ar \
      platform=unix \
      ARCH=aarch64 \
      WITH_DYNAREC=aarch64 \
      HAVE_OPENGLES3=1 \
      FORCE_GLES3=1 \
      HAVE_NEON=0 \
      HAVE_PARALLEL=0 \
      HAVE_PARALLEL_RSP=0
    BUILT_SO="$SRC_DIR/$CORE_FILENAME"
    ;;

  *)
    echo "ERROR: unsupported core key: $CORE_KEY" >&2
    exit 1
    ;;
esac

if [[ -z "$BUILT_SO" || ! -f "$BUILT_SO" ]]; then
  echo "ERROR: expected core output $CORE_FILENAME not found" >&2
  exit 1
fi

UPSTREAM_COMMIT="$(git -C "$SRC_DIR" rev-parse --short=12 HEAD)"
aarch64-linux-gnu-strip --strip-unneeded "$BUILT_SO"

echo "=== Dynamic dependencies (NEEDED) for $CORE_FILENAME ==="
NEEDED_LIBS="$(aarch64-linux-gnu-readelf -d "$BUILT_SO" | awk '/\(NEEDED\)/ { gsub(/[\[\]]/, "", $5); print $5 }')"
echo "$NEEDED_LIBS"
BAD_LIBS=""
while IFS= read -r lib; do
  [[ -z "$lib" ]] && continue
  case "$lib" in
    libc.so.*|libm.so.*|libstdc++.so.*|libgcc_s.so.*|ld-linux-aarch64.so.*|libpthread.so.*|libdl.so.*|librt.so.*|libGLESv2.so.*|libEGL.so.*) ;;
    *) BAD_LIBS="${BAD_LIBS} ${lib}" ;;
  esac
done <<< "$NEEDED_LIBS"
if [[ -n "$BAD_LIBS" ]]; then
  echo "ERROR: $CORE_FILENAME has non-base dynamic dependencies:$BAD_LIBS" >&2
  exit 1
fi

cd "$REPO_ROOT"
python3 "$REPO_ROOT/scripts/pack-fxp.py" \
  --meta "$META_JSON" \
  --so "$BUILT_SO" \
  --out-dir "$OUT_DIR" \
  --upstream-commit "$UPSTREAM_COMMIT"
