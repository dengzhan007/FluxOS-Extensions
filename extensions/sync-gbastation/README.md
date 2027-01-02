# GBAStation 电池存档同步 (`sync-gbastation`)

通过 FluxUI Web 端「云同步 → 同步扩展」按需启用 GBAStation 局域网电池存档同步：

- 支持 GBA / GB / GBC 电池存档（`.sav` / `.srm`）。
- 只需填写 GBAStation 局域网地址（例如 `http://192.168.1.23:8080`），无需账号密码。
- 支持只读诊断预演、双向同步、仅拉取、仅推送；本地记录上次同步基线 SHA-256，防止误覆盖。
- 上传完成后自动回读校验 SHA-256，覆盖本地存档前自动写入 `.cloud_backup/` 备份。
