# FluxOS-Extensions

为 **Pocket AIS（RK3562 / aarch64）** 的 [FluxOS](https://github.com/dengzhan007/FluxOS) 与 [FluxUI](https://github.com/dengzhan007/FluxUI) 提供按需安装的 **`.fxp` 扩展包仓库**——涵盖 **46 个原生 64 位 Libretro 模拟核心** 与 **第三方存档同步扩展（SaveDeck / GBAStation）**。

所有扩展均通过 GitHub Actions 统一在 Ubuntu 22.04（glibc 2.35 基线）交叉编译、自动执行 ELF64 / 动态库依赖安全门禁并发布至 [GitHub Releases](https://github.com/dengzhan007/FluxOS-Extensions/releases/latest)，**仅安装至 TF 卡，对内置 eMMC 严格零写入**。

> **生态三仓联动**
> - **系统底座**：[`dengzhan007/FluxOS`](https://github.com/dengzhan007/FluxOS)
> - **掌机前端与 Web 管理台**：[`dengzhan007/FluxUI`](https://github.com/dengzhan007/FluxUI)
> - **扩展商店（本仓）**：[`dengzhan007/FluxOS-Extensions`](https://github.com/dengzhan007/FluxOS-Extensions)

---

## 快速安装

1. 确保 Pocket AIS 已连接 Wi-Fi，在浏览器打开 FluxUI Web 管理台：`http://<掌机IP>:8080`。
2. 进入 **「扩展中心」**，系统会自动拉取本仓最新发布的 `catalog.json` 目录（网络受限时可在页面顶部配置自定义 **GitHub 镜像前缀**）。
3. 支持三种安装方式：
   - **商店一键安装 / 批量安装**：勾选多个核心或同步扩展一键下载安装。
   - **URL 直装**：直接粘贴任意 `.fxp` 下载链接安装。
   - **本地上传**：从 [Releases](https://github.com/dengzhan007/FluxOS-Extensions/releases/latest) 手动下载 `.fxp` 文件后拖入上传。
4. 安装完成后自动落盘至 TF 卡（核心自动注册到对应平台，可在「核心管理」随时设为平台默认核心）。

---

## 已收录扩展一览

### 1. 存档同步扩展（Sync `.fxp` · 2 个）

以独立工具类 `.fxp` 按需安装运行，不膨胀 FluxUI 主程序体积：

| 扩展名称 | 用途 |
| --- | --- |
| **SaveDeck** | 跨设备游戏存档同步适配器 |
| **GBAStation** | GBAStation 平台云端存档同步适配器 |

### 2. Libretro 模拟核心（Core `.fxp` · 共 46 个）

| 批次 | 数量 | 包含核心 |
| --- | --- | --- |
| **Batch 1 · 首批刚需补齐** | 4 | `melondsds` (NDS)、`arq_gba` (GBA)、`gpsp` (GBA 高速)、`easyrpg` (RPG Maker 2000/2003) |
| **Batch 2 · 3D/街机主力收编** | 4 | `mupen64plus_next` (N64)、`fbneo` (街机)、`ppsspp` (PSP)、`yabasanshiro` (土星) |
| **Batch 3 · 主流经典平台** | 10 | `gambatte` (GB/GBC)、`fceumm` (FC/NES)、`snes9x2010` (SFC/SNES)、`genesis_plus_gx` (MD/SMS/GG)、`picodrive` (MD/32X)、`pcsx_rearmed` (PS1)、`flycast` (DC/Naomi)、`beetle_pce_fast` (PCE)、`fbalpha2012` (街机)、`mame2003_plus` (街机) |
| **Batch 4 · 经典掌机与冷门主机** | 13 | `beetle_wswan` (WS/WSC)、`beetle_ngp` (NGP/NGPC)、`beetle_supergrafx` (SuperGrafx)、`beetle_vb` (Virtual Boy)、`beetle_pcfx` (PC-FX)、`handy` (Atari Lynx)、`pokemini` (Pokémon Mini)、`stella` (Atari 2600)、`a5200` (Atari 5200)、`prosystem` (Atari 7800)、`bluemsx` (MSX)、`opera` (3DO)、`neocd` (Neo Geo CD) |
| **Batch 5 · 多核心备选与进阶增强** | 11 | `swanstation` (PS1 高精度)、`snes9x` / `snes9x2005_plus` / `beetle_supafaust` (SFC 多档)、`nestopia` / `quicknes` (FC 多档)、`sameboy` / `tgbdual` (GB/GBC 精确/双机)、`genesis_plus_gx_wide` (MD 宽屏)、`parallel_n64` (N64)、`beetle_pce` (PCE 精确) |
| **按需独立配方（纳入全量 `all`）** | 4 | `mgba` (GBA)、`dosbox_pure` (DOS)、`fake08` (PICO-8)、`scummvm` (ScummVM) |

---

## 构建与质量门禁

每个 `.fxp` 产物在打包阶段都必须通过自动化检查：

1. **架构校验**：严格为 `ELF64 AArch64` 共享库，杜绝 32 位 ARM 混装。
2. **ABI / 依赖白名单**：基于 Ubuntu 22.04 交叉编译（glibc `<= 2.35`，兼容 Pocket AIS 运行时），`zlib` 静态链接（`.a`），仅允许依赖系统基础库与 Mali `libGLESv2.so.2` / `libEGL.so.1`。
3. **增量目录合并**：按批次或单核心触发 `Build Core .fxp Packs` 工作流时，自动拉取当前最新 Release 的 `catalog.json` 执行增量合并，不会丢失其他批次条目。

---

## 仓库目录结构

```text
FluxOS-Extensions/
├── .github/workflows/build-cores.yml  # 全量/分批/单核心 CI 构建与 GitHub Release 自动发布
├── recipes/                           # 46 个核心的编译配方与元数据
├── extensions/                        # SaveDeck / GBAStation 存档同步扩展源码
└── scripts/
    ├── build-core.sh                  # aarch64 核心编译、ELF/NEEDED 校验与 .fxp 打包
    ├── pack-sync-fxp.py               # 工具类同步扩展 .fxp 打包脚本
    └── build-catalog.py               # 生成并增量合并 catalog.json
```

## 手动触发构建

在 GitHub Actions 选择 **Build Core .fxp Packs (Pocket AIS aarch64)** → **Run workflow**：
- `core`：可选 `all`（全部 46 核心）、`batch1` ～ `batch5`、`default` 或任意单个核心名称。
- `publish_release`：勾选后自动上传产物至指定 `release_tag` 并更新 `latest` Release。
