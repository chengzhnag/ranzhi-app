# 然之 App · Android APK 打包指南（V1）

> 适用：Windows / macOS / Linux 电脑。需要先装好 Flutter 和 Android SDK。
> 本项目只做 Android 本地打包，不做应用商店上架。

## 一、环境准备（一次性）

### 1. 安装 Flutter SDK
到 https://docs.flutter.dev/get-started/install 下载对应系统版本，解压后把 `flutter/bin` 加进 PATH：

```bash
flutter --version      # 能打印版本号即成功
flutter doctor         # 检查环境，按提示补齐 Android toolchain
```

### 2. 安装 Android Studio（含 Android SDK）
- 安装后打开 `Settings/Preferences → Appearance & Behavior → System Settings → Android SDK`
- 勾选 **Android SDK Command-line Tools** 和 **Android SDK Platform 33**（或更高）
- 运行 `flutter doctor --android-licenses`，一路按 y 同意

### 3. 检查 Java（Android Studio 自带 JDK 即可）
```bash
flutter doctor
# 看到 [√] Android toolchain 就说明 OK
```

## 二、生成签名密钥（发布版必需）

在项目目录执行（密码自己记牢）：

```bash
keytool -genkey -v -keystore ranzhi-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias ranzhi
```

然后把 `android/key.properties.example` 复制为 `android/key.properties`，改成：

```properties
storePassword=你设的密钥库密码
keyPassword=你设的密钥密码
keyAlias=ranzhi
storeFile=/你的绝对路径/ranzhi-release.jks
```

> ⚠️ `key.properties` 和 `.jks` 绝对不要提交到 Git 或发给别人。

## 三、打包 APK

```bash
cd ranzhi_app
flutter pub get
flutter clean

# 方式 A：出通用 APK（所有架构通用，体积稍大，最省事）
flutter build apk --release

# 方式 B：按架构分包（体积更小，手机上装对应的那个）
flutter build apk --release --split-per-abi
```

产物位置：
- 方式 A：`build/app/outputs/flutter-apk/app-release.apk`
- 方式 B：`build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` / `app-arm64-v8a-release.apk`

## 四、真机安装测试

1. 手机打开「开发者选项」→ 允许「USB 调试」
2. USB 连电脑后执行：

```bash
flutter devices
flutter install          # 或直接 adb install app-release.apk
```

3. 或者把 `app-release.apk` 传到手机，用文件管理器点开安装（需允许"安装未知来源应用"）。

## 五、首次打开会看到什么

1. 首次启动 → 「设置主密码」页（至少 6 位，务必记住，**忘记无法找回**）
2. 设置完成 → 自动创建加密数据库 → 进入「然之」工具箱首页
3. 点「密码库」→ 新增第一条记录 → 可搜索 / 显示隐藏 / 复制密码
4. 右上角 🔒 可随时锁定回解锁页；锁定后可用主密码解锁（指纹解锁入口已预留：设置页可开启生物识别开关后生效）

## 六、常见报错排查

| 报错 | 原因 | 解决 |
|---|---|---|
| `cmdline-tools not found` | 没装 Android SDK Command-line Tools | Android Studio SDK Manager 里勾装 |
| `Gradle build failed` | 依赖/缓存问题 | `flutter clean` 后重跑；检查网络代理 |
| `keystore password was incorrect` | key.properties 密码不对 | 重新核对 storePassword / keyPassword |
| `Provisioning profile` 错误 | 这是 iOS 问题 | V1 只做 Android，忽略 |
| `Android license status unknown` | 许可证没同意 | `flutter doctor --android-licenses` |
| `minSdkVersion 23` 相关报错 | 某些老插件要求 | 本项目已设 minSdk 23，勿改低 |
| 手机装不上 | 未允许未知来源 | 设置里打开"安装未知应用"权限 |

## 七、V2 预告（WebDAV 同步）
V2 会新增 `webdav_client` 与 `connectivity_plus` 依赖，并在清单里加 `INTERNET` 权限；
同步前务必确认 `android:usesCleartextTraffic="false"` 并只用 HTTPS 地址。

## 八、版本边界
- 本指南只覆盖本地打包；应用商店上架、备案、资质审核不在范围内。
- 安卓 APK 可直接安装；iOS 如需 IPA 需苹果开发者证书或 TestFlight。
