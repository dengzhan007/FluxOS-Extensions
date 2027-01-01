# FluxOS-Extensions

面向 **Pocket AIS**（RK3562 / 4×Cortex-A53 / 2GB RAM / Mali-G52 / 1024×768 4:3）的按需模拟器核心与平台扩展包仓库。

所有扩展均以 **`.fxp`（FluxOS Pack）** 独立分发，不与 FluxOS 镜像或 FluxUI 本体捆绑；用户可在掌机 Web 管理台的 **「平台与扩展 → 扩展中心」** 按需拖拽上传安装与一键卸载，安装文件全部落盘 TF 卡（`/mnt/sdcard/Cores`、`/mnt/sdcard/Config/platforms.d`），绝不写入内部 eMMC。

## 首批核心包（Batch 1 · 默认构建）

| ID | 核心文件名 | 适用平台 | 上游仓库 | 特点说明 |
|---|---|---|---|---|
| `core-melondsds` | `melondsds_libretro.so` | NDS | `JesseTG/melonds-ds` | 内置 FreeBIOS、ARM64 JIT、多双屏布局与触控笔映射 |
| `core-arq-gba` | `arq_gba_libretro.so` | GBA / GB / GBC | `Arqulation/arqGBA` | 全重编译（Full Recompiler）高性能 GBA 核心 |
| `core-gpsp` | `gpsp_libretro.so` | GBA | `libretro/gpsp` | ARM64 dynarec 极速省电 GBA 核心 |
| `core-easyrpg` | `easyrpg_libretro.so` | RPG Maker 2000/2003 | `EasyRPG/Player` | 同包附带 `platforms.d/easyrpg.toml`，装完即出现平台 |

## 第二批核心包（Batch 2 · 默认构建，收编 TF 卡散落核心）

| ID | 核心文件名 | 适用平台 | 上游仓库 | 特点说明 |
|---|---|---|---|---|
| `core-mupen64plus-next` | `mupen64plus_next_libretro.so` | N64 | `libretro/mupen64plus-libretro-nx` | ARM64 dynarec + GLideN64 GLES3（覆盖 eMMC Vulkan-only 版，适配 Mali-G52） |
| `core-fbneo` | `fbneo_libretro.so` | 街机 / NeoGeo / CPS1-3 | `libretro/FBNeo` | 最新上游 FinalBurn Neo 街机核心 |
| `core-ppsspp` | `ppsspp_libretro.so` | PSP | `hrydgard/ppsspp` | ARM64 JIT + Mali-G52 GLES2/GLES3 渲染（补齐 eMMC 缺失的 libretro 版） |
| `core-yabasanshiro` | `yabasanshiro_libretro.so` | Sega Saturn | `libretro/yabause` (`yabasanshiro`) | ARM64 SH-2 dynarec + GLES3 硬件渲染 |

## 按需手动构建核心（`workflow_dispatch`，eMMC 已有较新 64 位版）

| ID | 核心文件名 | 适用平台 | 上游仓库 | 特点说明 |
|---|---|---|---|---|
| `core-mgba` | `mgba_libretro.so` | GBA / GB / GBC | `mgba-emu/mgba` | 最新上游高精度 GBA 核心 |
| `core-dosbox-pure` | `dosbox_pure_libretro.so` | DOS | `schellingb/dosbox-pure` | 直接运行 `.zip`/`.dosz`、手柄自动映射与即时存档 |
| `core-fake08` | `fake08_libretro.so` | PICO-8 | `jtothebell/fake-08` | 开源轻量 PICO-8 虚拟机，支持 `.p8`/`.p8.png` |
| `core-scummvm` | `scummvm_libretro.so` | ScummVM | `scummvm/scummvm` | 经典点击冒险游戏引擎合集 |

## 构建与校验约束

- **工具链环境**：`ubuntu-22.04` + `aarch64-linux-gnu-gcc/g++`（glibc 2.35 基线），避免引入 `GLIBC_2.39+` 导致掌机端 `dlopen` 失败。
- **架构优化**：针对 RK3562 4×A53 使用 `-march=armv8-a -mcpu=cortex-a53`。
- **动态库硬门禁**：仅允许 glibc/libstdc++/libgcc 基础库与 Mali-G52 硬件渲染所需的 `libGLESv2.so.*` / `libEGL.so.*`，其它第三方库均静态链接，拒绝 `libGL.so.*` / `libX11.so.*` / `libz.so.*` 等未内置动态依赖。
- **打包校验**：`scripts/pack-fxp.py` 自动验证 `ELF64 + EM_AARCH64 (183)`、检查最高 `GLIBC_*` 符号版本、计算精确文件大小与 SHA-256 并生成 `pack.json`（schema v1）。
- **目录索引**：`scripts/build-catalog.py` 汇总生成 `dist/catalog.json`，供 Web 端在线扩展目录直连。
