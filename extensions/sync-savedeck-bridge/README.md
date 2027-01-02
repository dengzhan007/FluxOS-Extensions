# SaveDeck 电池存档桥 (`sync-savedeck-bridge`)

通过 FluxUI Web 端「云同步 → 同步扩展」按需启用 SaveDeck WebDAV 电池存档互通：

- 仅处理单电池存档（`.sav` / `.srm`），多存档包自动安全跳过。
- 默认提供「只读诊断预演」，确认匹配结果后再执行双向同步、仅拉取或仅推送。
- 支持直接复用 FluxUI 已保存的 WebDAV 配置档，或单独填写 WebDAV 地址与账号。
- 支持平台映射（如 `GBA hack = GBA`）与游戏别名映射（如 `GBA/龙珠大冒险 = Dragon Ball - Advanced Adventure`）。
- 覆盖本地存档前自动写入 `.cloud_backup/` 备份。
