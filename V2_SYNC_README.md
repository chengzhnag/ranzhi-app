# 然之 V2 · WebDAV 同步开发说明

> V2 已完成代码开发并通过本地静态分析与单元测试。**未构建 APK**（按约定，等你下令再整体构建）。

## 本次实现范围

| 功能 | 状态 | 说明 |
|---|---|---|
| WebDAV 同步服务 | ✅ | 上传/下载加密 db 文件、ETag 乐观锁、冲突三选一、下载前备份、试解密校验 |
| 同步设置页 | ✅ | 服务器/账号/密码/路径/自动同步开关、测试连接、立即同步、清除配置 |
| 工具箱入口 | ✅ | 「云同步」卡片，显示是否已配置 |
| 自动同步 | ✅ | 开启后解锁成功静默上传；遇冲突不自动覆盖，交给手动 |
| 密码库统计 | ✅ | 分类分布环形图 + 密码强度分布条形图（纯自绘，无新依赖） |

## 关键设计：为什么这样同步

1. **只传加密文件**：同步的是 SQLCipher 加密后的 `ranzhi_vault.db` 本身。
   服务器（坚果云/Nextcloud/NAS）拿到的全是密文，**密钥永不离开手机**。
2. **ETag 乐观锁**：上传带 `If-Match`，若远端已被别的设备改过，服务器返回 412，
   App 立即中止并提示，绝不盲目覆盖。
3. **冲突不自动合并**：两边都改过时弹窗让你选「用本机覆盖 / 用云端覆盖 / 取消」，
   密码条目不做自动合并——自动合并密码极易出错。
4. **下载先验证**：下载的文件先用当前主密码试解密，成功才替换本地，替换前留备份。
   若云端数据不是同一主密码加密的，保留本地不动。
5. **零第三方依赖**：WebDAV 用 `dart:io` 的 HttpClient 手写（PROPFIND/GET/PUT/MKCOL/DELETE），
   避免在当前 Dart 2.17 老环境引入不兼容的包。

## 文件清单

```
lib/features/sync/
├── data/
│   ├── sync_config.dart        # 配置模型
│   ├── webdav_client.dart      # WebDAV 客户端（含 ETag 解析、异常类型）
│   └── sync_repository.dart    # 同步业务逻辑、冲突决策
└── ui/
    └── sync_settings_page.dart # 同步设置页
lib/features/password_vault/ui/stats_page.dart  # 统计图表（自绘）
lib/core/storage/
├── secure_store.dart           # +WebDAV 凭据/ETag/同步时间存取
└── vault_database.dart         # +文件路径/getter、+试解密打开
lib/features/password_vault/data/vault_repository.dart  # +统计查询
lib/features/toolbox_home/ui/toolbox_home_page.dart     # +云同步入口、自动同步
```

## 用户怎么用

1. 解锁密码库 → 工具箱首页点「云同步」。
2. 填 WebDAV 地址、账号、密码：
   - **坚果云**：地址 `https://dav.jianguoyun.com/dav/`，密码要用「应用密码」（不是登录密码），在坚果云网页版生成。
   - **Nextcloud / 群晖 NAS**：填入各自的 WebDAV 地址与账号密码。
3. 远程路径保持默认 `ranzhi/vault.db` 即可。
4. 点「测试连接」确认能连上，再「保存配置」。
5. 点「立即同步」；需要多设备自动跟进可打开「解锁后自动同步」。

## 安全边界

- WebDAV 凭据也存在 Android Keystore（系统保险箱），不明文落盘。
- `allowBadCertificate=true`：为兼容家用 NAS 自签名证书，牺牲了证书校验——
  这意味着理论上可能遭遇中间人；但传输内容本身是 SQLCipher 密文，即使被截获也读不出密码。
- 忘记主密码仍无法找回（本地加密的固有特性），云端密文同样解不开。

## 本地验证结果

- `flutter analyze`：**No issues found**
- `flutter test`：**6 项单元测试全部通过**
- 未做：真机 WebDAV 联调（沙箱无 Android SDK、无真实网盘账号）。
  真实网络行为（PROPFIND/PUT/GET、ETag 头格式）建议构建后用坚果云实测一次。

## ⚠️ 待办：V1 真机闪退问题

V1 的真机闪退尚未最终定位。当前 main 分支已包含「自诊断版」代码：
全局异常捕获 + 原生启动日志，等待构建 v1.0.3 后在真机复现拿错误信息。
**建议在构建 V2 前先用诊断版定位闪退**，因为 V2 也依赖 App 能正常启动。

## 构建约定

按你的要求：**改代码不自动构建**。需要出包时你明确说「构建」，
我再统一打 tag 触发 GitHub Actions 生成 APK 到 Releases。
