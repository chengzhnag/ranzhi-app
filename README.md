# 然之（ranzhi_app）

> 把常用工具，收进一个地方。数据默认只在本机，安全由你掌控。

然之是一款 **Android 私人工具箱**，基于 Flutter 开发，绝大多数数据默认保存在手机本地：
密码库用主密码加密，时光记与行迹攻略的照片文字也只留在本机，需要时再通过你自己的 WebDAV 做云备份；
「云端瞬间」与「滴答日记」是仅有的两个需要连网的模块，连接的都是你自己部署的服务，不经过第三方中转。

- 10 个模块：**密码库 · 时光记 · 行迹攻略 · 投屏排播 · 文件快传 · 拼图工坊 · 娱乐计分 · 云端瞬间 · 滴答日记 · 借还账本**，首页顺序可自由拖动调整
- 4 套主题：松青（默认）、暖白 · 赤陶、冷白 · 墨黑、雾白 · 无花果
- 仅 Android（arm64-v8a），APK 通过 GitHub Releases 分发，支持 App 内检查更新

---

## 功能模块

### 密码库

- 主密码解锁，支持系统指纹 / 生物识别
- 条目管理：分组、搜索、复制（安全剪贴板定时清空）
- 强密码生成器、密码强度校验
- 本地备份导出 / 导入
- WebDAV 云同步：手动同步 + 自动同步，冲突时提示到同步页处理
- 安全细节：切后台超时自动锁定、防截屏、锁定后需重新解锁

### 时光记

- 建主题记录变化：同一主题按时间记录照片与文字，前后对比一目了然
- 成长拼图、记录对比、时间线查看
- 拍摄提醒与通知
- 回收站（删除可恢复）
- 导出与 WebDAV 云备份

### 行迹攻略

- 粘贴攻略文字，按行与句末标点「大爆炸」拆成小块，点选或滑选后组成自己的行程
- 章节增删改、拖动排序、原文与拆解块对照编辑
- 一键导出图片并可调起系统分享
- WebDAV 云备份与多设备合并

### 投屏排播

- 选择电视前先检查手机 Wi-Fi 开关，未打开时给出提示并可一键跳到系统 Wi-Fi 设置
- 自动搜索局域网里的 DLNA / UPnP 电视（电视端无需安装 App）
- 选择多个视频，按顺序连播；视频与广告均支持长按整行拖动排序、移除撤销
- 内部广告库：从手机本地添加视频，或从 WebDAV 目录下载广告素材入库；「选择广告」只从广告库勾选，库中删除广告会同步取消已选
- 播放规则：每隔 1–120 分钟插播一条广告（可开关、可随机），广告播完自动跳回原视频刚才的进度；视频播完可循环
- 息屏播放：前台服务 + 唤醒锁保证按电源键或「立即息屏」后继续投屏，通知栏一键停止

### 文件快传

- 一次多选任意类型文件（照片、视频、文档等，走系统文件选择器，不需要存储权限）
- 一键开启局域网文件服务：手机变成临时下载站，附近设备用浏览器打开地址即可看到文件列表并点击下载
- 传递中页展示访问地址、一键复制与扫码二维码，附近设备扫码就能打开
- 浏览器端支持原始文件名下载、流式传输与 Range 断点续传
- 息屏 / 切后台继续：前台服务 + 唤醒锁 + 通知栏常驻，通知栏可直接停止传递
- 安全收尾：退出传递页会先确认并关闭服务；手机未打开 Wi-Fi 时给出提示并可跳到系统 Wi-Fi 设置

### 拼图工坊

- 从相册一次多选图片，拼成一张完整大图：九宫格 3×3、四宫格 2×2、横向、纵向、左右 / 上下对拼，以及心形 / 字母创意模板（字母可选 L/O/V/E/I/U）
- 可调间距、背景色、圆角与导出清晰度（2×/3×），实时预览；形状模板在图片不足时自动循环铺满
- 生成后查看大图，一键保存到相册（Pictures/然之拼图）或调起系统分享
- 全程在手机本地拼接，图片不上传云端

### 娱乐计分

- 同一 Wi-Fi 下多人实时计分：手机开一局，其他玩家用浏览器扫码即可加入，无需各自安装 App
- 房主可选择自己是否参与对局：参与时和别人一样有分数、可改名；不参与时作为管理员给任意玩家增减分数
- 开局后可随时新增玩家，通过底部抽屉展示二维码与专属加入链接（带局内口令，旧链接无法混入）
- 网页端与 App 端分数实时同步，支持心跳保活与切回前台自动重连刷新
- 结束对局后两端同时展示结算卡片，并可回看「对局存档」里的历史分数与结算

### 云端瞬间

- 基于开源项目 [moments-workers](https://github.com/chengzhnag/moments-workers) 的独立手机客户端，首次打开展示项目信息并引导填写自己部署的域名
- 支持登录 / 初始化管理员账号、图文视频记录浏览、下拉刷新与分页加载、点赞与评论（可删除自己的评论，管理员可删全部）
- 管理员可发布文字（支持换行，最多 500 字）与最多 9 个图片/视频，也可删除任意瞬间
- 图片磁盘缓存并按屏幕像素密度解码，加载失败静默留白；图片全屏预览、视频 App 内播放，均可一键下载到手机相册，不跳转浏览器
- 单站点配置，域名 / 登录凭证存系统保险箱，可在设置页查看账号头像、退出登录或重新配置域名

### 滴答日记

- 基于开源项目 [dida-diary](https://github.com/chengzhnag/dida-diary) 的独立手机客户端，首次打开展示项目信息并引导填写自己部署的域名
- 双重密码保护：管理密码（`ADMIN_PASS`）登录换取 7 天有效的凭证，时光锁密码（`DIARY_PASS`）解锁日记列表，后者仅本会话有效
- 日记列表按日期倒序，支持关键词搜索（标题 / 正文 / 标签 / 分类）、日期区间筛选、下拉刷新与分页加载
- 新建 / 编辑 / 删除日记，多行正文、日期选择、Markdown 格式开关、分类与标签
- AI 润色：6 种预设风格（简洁有力 / 诗意优美 / 专业正式 / 轻松自然 / 温暖感性 / 幽默趣味）与自定义提示词，润色结果可复制或一键回填正文（需在服务端绑定 Cloudflare AI）
- 轻量 Markdown 渲染预览：编辑页可随时切换查看标题、加粗、列表、引用、代码块与链接的实际效果
- JSON 备份导入导出：一键导出全部日记到文件通过系统分享保存，或从本地 `.json` 备份恢复，与网页版备份格式通用
- 单站点配置，域名 / 登录凭证存系统保险箱，可在设置页退出登录或重新配置域名

### 借还账本

- 按「人」记录借出（别人欠我）与借入（我欠别人）的金额、日期、说明与还款状态，顶部汇总累计借出 / 累计借入，按人列表显示未结清净额
- 每笔记录支持附加多张图片与任意文件凭证（转账截图、借条照片、合同等，单个不超过 20MB），可点开图片全屏查看，删除记录或联系人时同步清理附件
- WebDAV 同步默认关闭，需用户手动开启并在已配置的多个 WebDAV 服务中自行选定一个；切换服务时各自独立记录同步基线，互不干扰
- 在 `<basePath>/ranzhi/loan_ledger/` 下同步「清单 + 附件」；采用 ETag 版本号检测冲突，两边都改过时由用户选边，绝不自动覆盖

### 设置与更新

- WebDAV 服务器管理（密码库、时光记、行迹攻略、投屏广告素材、借还账本共用账号）
- 主题切换
- App 更新：检查 GitHub Releases 新版本并下载安装，下载中可随时取消

---

## 下载安装

前往 [Releases](https://github.com/chengzhnag/ranzhi-app/releases) 下载最新的 `ranzhi-<版本>-arm64-v8a.apk`：

1. 下载 APK 到手机
2. 允许「安装未知来源应用」
3. 点击安装，覆盖安装会保留数据（签名证书固定不变）

也可以在已安装的 App 内通过「设置 → App 更新」检查并下载。

> 仅提供 arm64-v8a 架构安装包，适用于绝大多数现代 Android 手机。

---

## 技术栈

| 项 | 说明 |
| --- | --- |
| 框架 | Flutter 3.0.0 · Dart 2.17（`sdk: ">=2.17.0 <3.0.0"`） |
| 平台 | Android（Kotlin 原生通道，包名 `com.ranzhi.ranzhi_app`） |
| 密码库加密 | 纯 Dart：PBKDF2-HMAC-SHA256（10 万次迭代）派生密钥，AES-256-GCM 加密整个数据文件，原子写盘 |
| 本地存储 | JSON / 二进制文件（`path_provider` 应用目录），不依赖任何加密类原生 .so |
| 网络同步 | 自研轻量 WebDAV 客户端（Basic Auth、PROPFIND 列目录、带进度流式下载） |
| 投屏 | Kotlin 原生实现：SSDP 发现、内置 HTTP Range 拉流服务、UPnP AVTransport SOAP 控制、前台服务与唤醒锁 |
| 文件快传 | Kotlin 原生 HTTP 文件服务（目录页 + Range 下载 + 流式读取 `content://`）、前台服务与唤醒锁；纯 Dart 二维码生成，无额外依赖 |
| 拼图工坊 | 纯 Dart 拼图画布（`RepaintBoundary` 截图导出 PNG）、几何布局与形状掩码；复用系统照片选择器，Kotlin 用 MediaStore 保存到相册 |
| 娱乐计分 | Kotlin 原生手写 WebSocket 服务 + 单文件 HTML 网页（由服务端注入主题变量），心跳保活与前台重连；Dart 侧负责页面与本地存档 |
| 云端瞬间 | 纯 Dart REST 客户端（`dart:io` HttpClient），对接自建 moments-workers 的登录、记录、上传与删除接口；登录凭证存系统保险箱 |
| 滴答日记 | 纯 Dart REST 客户端，对接自建 dida-diary 的双重鉴权、日记增删改查、搜索与日期筛选、AI 润色与 JSON 备份接口；内建轻量 Markdown 渲染预览，域名与凭证存系统保险箱，时光锁仅本会话有效 |
| 借还账本 | 本地 `ledger.json` 清单 + 附件目录存储，原子写入；复用 `WebDavClient` 与全局 WebDAV 账号做「清单 + 附件」同步，ETag 乐观锁检测冲突并由用户选边 |

主要依赖：`pointycastle`（AES-GCM）、`crypto`、`local_auth`（生物识别）、`flutter_secure_storage`、`path_provider`、`path`、`file_picker`（选图选视频）、`cached_network_image`（图片磁盘缓存）、`video_player`（App 内视频播放）、`url_launcher`（打开外链）。

---

## 本地开发

### 环境要求

- Flutter 3.0.0（stable）
- JDK 11（Flutter 3.0 + Gradle 7.4 不兼容 JDK 17）
- Android SDK（含 Command-line Tools、Platform 33+）

```bash
flutter pub get
flutter analyze        # 静态检查
flutter test           # 全量单元与页面测试
flutter run            # 连接真机调试
```

### 本地打包

本地生成签名 APK、keystore 配置与常见报错排查见 [BUILD_GUIDE.md](BUILD_GUIDE.md)。

---

## 构建与发布（CI）

仓库使用 GitHub Actions：见 [`.github/workflows/build-apk.yml`](.github/workflows/build-apk.yml)。

- **正式发布**：推送 `v*` 标签（如 `v1.8.6`）→ 自动构建 `ranzhi-<版本>-arm64-v8a.apk` 并发布到 Releases
- **测试构建**：在 Actions 页面手动 Run workflow → 仅上传 artifact，不发布 Release
- 发布说明取当前标签的提交正文（`git log`），因此每次提交请写清更新内容
- 签名密钥通过仓库 Secrets 注入：`KEYSTORE_BASE64`、`KEYSTORE_PASSWORD`、`KEY_PASSWORD`、`KEY_ALIAS`
- 每次改动递增 `pubspec.yaml` 的 `version`（如 `1.8.6+1`）

### 发布步骤

```bash
# 1. 提交改动并推送 main
git add -A && git commit -m "更新内容……" && git push origin main

# 2. 打标签并推送，触发 CI 构建与发布
git tag v1.8.6
git push origin v1.8.6

# 3. 等待 GitHub Actions 完成，核验 Release 资产与签名
```

---

## 目录结构

```
lib/
├── main.dart                     # 入口：初始化、原生通道、自动备份监听
├── app.dart                      # MaterialApp、主题、路由
├── core/
│   ├── crypto/key_derivation.dart      # PBKDF2 主密码派生与校验值
│   ├── storage/                        # 密码库加密文件、备份格式、安全存储、会话
│   └── utils/                          # 自动锁定、防截屏、安全剪贴板、密码强度、错误上报
├── features/
│   ├── home_shell/               # 底部导航外壳
│   ├── toolbox_home/             # 首页：品牌封面 + 便当格模块入口
│   ├── password_vault/           # 密码库（数据层 + 页面）
│   ├── moments/                  # 时光记（主题、记录、拼图、对比、回收站、同步）
│   ├── travel_guides/            # 行迹攻略（拆节、编辑、导出图片、云备份）
│   ├── cast/                     # 投屏排播（原生桥接、内部广告库、设备页、播放调度）
│   ├── file_share/               # 文件快传（原生桥接、二维码、选文件页、传递中页）
│   ├── photo_collage/            # 拼图工坊（几何布局、形状模板、画布渲染、选图页、结果页）
│   ├── score_board/              # 娱乐计分（开局、等待、计分、结算、存档、原生桥接）
│   ├── moments_cloud/            # 云端瞬间（域名配置、登录、API、记录流、发布、评论、视频播放）
│   ├── dida_diary/               # 滴答日记（域名配置、双重鉴权、列表与编辑、AI 润色、Markdown 预览、JSON 备份、API）
│   ├── loan_ledger/              # 借还账本（模型、本地存储、WebDAV 同步、总览/明细/编辑/同步页）
│   ├── sync/                     # WebDAV 账号、客户端、密码库同步
│   └── settings/                 # 设置、App 更新
└── shared/                       # 主题令牌、通用 UI 组件（Rz*）
android/app/src/main/kotlin/…     # 原生能力：投屏、文件快传、拼图保存相册、娱乐计分 WebSocket 与网页、时光记媒体与提醒、备份、剪贴板、更新
test/                             # 单元测试与页面测试（flutter test，150+ 项）
```

---

## 数据与隐私

- 密码库、时光记、行迹攻略、投屏排播的数据默认只保存于本机应用目录；文件快传只在传递期间临时共享所选文件，不复制、不上传；拼图工坊在本地拼接，图片不上传云端
- 密码库文件始终是 AES-256-GCM 密文，主密码与派生密钥不落盘、不上传；主密码忘记后无法找回
- 只有在你主动配置并触发 WebDAV 同步 / 备份、或使用「App 更新」检查新版本时才会访问网络
- 投屏排播仅在局域网内搜索电视并由手机本地 HTTP 服务提供视频流，不经外网中转
- 文件快传仅在传递期间通过局域网 HTTP 提供所选文件的下载，停止或退出后立即关闭服务，不经过外网
- 拼图工坊生成的图片默认只存于 App 临时目录，只有用户主动保存到相册或分享时才写出
- 娱乐计分的实时服务跑在手机本机、仅同一局域网可访问，对局分数与存档保存在本机，不经过外网
- 云端瞬间连接的是你自行填写的 moments-workers 服务；域名与登录凭证只存本机系统保险箱，图片/视频直接与该服务交互，不经过任何第三方中转
- 滴答日记连接的是你自行填写的 dida-diary 服务；域名与登录凭证只存本机系统保险箱，时光锁密码不落盘，日记内容只与你的服务交互
- 无统计、无埋点、无广告 SDK

---

## 权限说明

| 权限 | 用途 |
| --- | --- |
| `INTERNET` / `ACCESS_NETWORK_STATE` | WebDAV 同步、检查更新、局域网投屏与文件快传、娱乐计分局域网服务、云端瞬间与滴答日记访问自建服务 |
| `USE_BIOMETRIC` / `USE_FINGERPRINT` | 指纹解锁密码库 |
| `CAMERA` | 时光记拍照记录 |
| `POST_NOTIFICATIONS` | 拍摄提醒、投屏、文件快传前台服务通知及娱乐计分服务保活提示 |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | 娱乐计分引导加入电池优化白名单，避免切后台/息屏后局域网服务被冻结 |
| `RECEIVE_BOOT_COMPLETED` | 设备重启后恢复拍摄提醒 |
| `REQUEST_INSTALL_PACKAGES` | App 内更新下载后安装 |
| `ACCESS_WIFI_STATE` / `CHANGE_WIFI_MULTICAST_STATE` | 局域网 SSDP 搜索电视、文件快传判断 Wi-Fi 与局域网地址 |
| `WAKE_LOCK` / `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_MEDIA_PLAYBACK` / `FOREGROUND_SERVICE_DATA_SYNC` | 投屏息屏后台继续播放、文件快传息屏 / 切后台继续下载 |
| `WRITE_EXTERNAL_STORAGE`（maxSdkVersion 28） | 拼图工坊在 Android 9 及以下保存图片到相册；Android 10+ 走 MediaStore 免权限 |

> 此外，清单声明了 http/https 的 `VIEW` 意图查询（`<queries>`），仅用于「云端瞬间」「滴答日记」打开项目主页或在线演示，不涉及额外权限。

---

## 其他文档

- [BUILD_GUIDE.md](BUILD_GUIDE.md)：本地打包完整步骤与常见报错排查
- [GITHUB_SETUP.md](GITHUB_SETUP.md)：仓库与 CI Secrets 配置说明
- [V2_SYNC_README.md](V2_SYNC_README.md)：云同步设计说明
- [CRASH_DIAGNOSIS.md](CRASH_DIAGNOSIS.md)：历史崩溃问题排查记录

---

## 版本

当前版本见 `pubspec.yaml` 的 `version` 字段；历史版本与更新说明见 [Releases](https://github.com/chengzhnag/ranzhi-app/releases)。
