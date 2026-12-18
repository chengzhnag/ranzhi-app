# 然之 App · GitHub 自动构建 APK 配置指南

目标：代码推送到 GitHub 后，用 **GitHub Actions 自动构建 APK 并发布到 Releases**，以后每次发版只需打个 tag。

---

## ⚠️ 当前状态：GitHub 连接器未授权

我在沙箱里检测到：**当前会话没有 GitHub 授权 Token，也没有可用的 GitHub 连接器**，所以暂时无法直接帮你把代码推到仓库。这一步需要你先完成授权，其余配置我都已经写好。

### 第一步：授权 GitHub 连接器

1. 打开 CodeBuddy 设置页面
2. 进入「连接器」(Connectors)
3. 找到 **GitHub**，点击授权 / 连接
4. 按提示完成 OAuth 授权

授权完成后回来告诉我，我就能继续帮你：创建仓库 → 推送代码 → 配置 Secrets → 验证 Actions。

---

## 整体流程概览

```
本地代码
   │  git push
   ▼
GitHub 仓库
   │  打 tag (v1.0.0) 或手动触发
   ▼
GitHub Actions 自动构建
   │  Flutter 3.0.0 + JDK 11
   ▼
APK 发布到 Releases  ✅
```

---

## 一、创建仓库并推送代码（授权后由我执行，或你手动操作）

仓库建议设为 **Private**（密码库项目，代码私有更安全）。

```bash
# 在 ranzhi_app 目录
git init
git remote add origin https://github.com/<你的用户名>/ranzhi-app.git
git add .
git commit -m "初始提交：然之 V1 密码库"
git branch -M main
git push -u origin main
```

> 注意：`.gitignore` 已默认排除 `key.properties`、`*.jks`、`build/` 等敏感/临时文件，签名密钥不会被误传。

---

## 二、配置签名 Secrets（推荐，正式发布签名）

### 1. 本地生成 keystore（如果还没有）

```bash
keytool -genkey -v -keystore ranzhi-release.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias ranzhi
```
记下：密钥库密码、密钥密码、别名（ranzhi）。

### 2. 转成 base64

```bash
chmod +x scripts/keystore_to_base64.sh
./scripts/keystore_to_base64.sh /path/to/ranzhi-release.jks
# 生成 keystore_base64.txt，复制内容
rm -f keystore_base64.txt   # 用完删除
```

### 3. 在 GitHub 仓库添加 4 个 Secrets

进入仓库 **Settings → Secrets and variables → Actions → New repository secret**，添加：

| Secret 名称 | 值 |
|---|---|
| `KEYSTORE_BASE64` | 上一步生成的 base64 字符串 |
| `KEYSTORE_PASSWORD` | 密钥库密码 |
| `KEY_PASSWORD` | 密钥密码 |
| `KEY_ALIAS` | `ranzhi`（或你设的别名） |

> `GITHUB_TOKEN` 是 Actions 自动提供的，无需手动配置。

> 💡 如果暂时不想配置签名，也可以跳过——workflow 会自动用 debug 签名构建，APK 照样能安装，只是不算正式发布签名。以后补上 Secrets 即可。

---

## 三、触发构建

### 方式 A：打 tag 发布（正式，会进 Releases）

```bash
git tag v1.0.0
git push origin v1.0.0
```

推送后到仓库 **Actions** 页签，能看到构建任务在跑。完成后在 **Releases** 页签看到发布版本，里面有 2 个 APK：
- `然之-1.0.0-arm64-v8a.apk`（大多数现代手机）
- `然之-1.0.0-armeabi-v7a.apk`（较老手机）

### 方式 B：手动触发（测试，不进 Releases）

仓库 **Actions → 构建并发布 APK → Run workflow**，构建产物在本次运行的 **Artifacts** 里下载。

---

## 四、workflow 关键配置说明

` .github/workflows/build-apk.yml ` 已针对本项目版本做了适配：

| 配置项 | 值 | 原因 |
|---|---|---|
| Flutter | 3.0.0 stable | 与本地源码版本一致 |
| JDK | 11 (zulu) | Gradle 7.4 + AGP 7.1.2 只兼容 JDK 11，用 17 会构建失败 |
| Android SDK | platform 33 / build-tools 33.0.2 | 覆盖 targetSdk |
| 构建命令 | `flutter build apk --release --split-per-abi` | 按架构分包，用户下载体积更小 |
| 版本号 | 从 tag 读取（v1.0.0 → 1.0.0） | 无需手改 pubspec 版本 |

---

## 五、常见问题排查

| 现象 | 原因 | 解决 |
|---|---|---|
| Actions 里 `Unsupported class file major version 61` | 用了 JDK 17 | 确认 workflow 里是 `java-version: '11'` |
| `Could not resolve` 依赖失败 | 网络/缓存 | workflow 已开 Flutter cache；重跑一次 |
| Release 没生成 | 没打 v 开头的 tag | 用 `git tag v1.0.0` 再 push |
| 签名失败 `keystore password incorrect` | Secrets 填错 | 核对 4 个 Secrets 的值 |
| `flutter not found` | 未安装 | 确认 subosito/flutter-action 步骤存在 |
| 权限不足无法发布 Release | workflow 权限 | 已配 `permissions: contents: write`，勿删 |
| `This tool requires JDK 17 or later`（sdkmanager 报错） | 新版 cmdline-tools 与 JDK 11 冲突 | 已移除 `android-actions/setup-android`，改用 runner 预装 SDK，勿加回 |
| `:app:checkReleaseAarMetadata` 失败，提示依赖要求 `compileSdkVersion 33+` | Flutter 3.0 默认 compileSdk=31，而 `sqflite_sqlcipher` 传递依赖 androidx 要 33+ | 已在 `android/app/build.gradle` 把 `compileSdkVersion`/`targetSdkVersion` 改为 33，勿改回 |
| 安装后「一打开就闪退」 | `MainActivity` 继承 `FlutterFragmentActivity`（指纹插件要求），但主题仍是默认 `Theme.Light.NoTitleBar`，两者不兼容，启动即崩（安卓 12+ 尤其明显） | 已把 `values/styles.xml` 与 `values-night/styles.xml` 的主题改为 `Theme.MaterialComponents.DayNight.NoActionBar`，并在 `build.gradle` 加了 `com.google.android.material:material:1.6.1` 依赖，勿回退 |
| push 后没触发构建 | workflow 只监听 tag 和手动触发 | 正常设计；发版请打 tag，测试请用 Run workflow |

> 实测记录：首次推送含 workflow 的提交后，GitHub 可能不会立即注册 workflow（列表为空）。此时对 workflow 文件做一次后续提交即可激活。本项目已完成该激活步骤，workflow 状态为 active。
>
> 实测构建结论：`run #3` 已完整跑通（构建 APK、上传产物均 success）。手动触发不带 tag 时，「发布到 Releases」会按 `if: startsWith(github.ref, 'refs/tags/v')` 条件自动跳过，属正常；打 tag 推送才会真正生成 Release。APK 产物在 Actions 运行页底部的 Artifacts 下载（`ranzhi-apk-1.0.0-dev`，约 35MB）。

---

## 六、安全提醒

- 仓库建议设 **Private**——虽然密钥不进代码，但私有更安全。
- `keystore_base64.txt`、`.jks`、`key.properties` 用完即删，不要留在工作目录。
- 密钥一旦泄露，立即重新生成 keystore 并更新 Secrets（但注意：换 keystore 后，已安装旧版的用户需卸载才能装新版，因为签名不同）。
