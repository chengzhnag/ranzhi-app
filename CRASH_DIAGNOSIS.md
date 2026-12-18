# 崩溃诊断说明（临时脚手架）

> 本版本为定位"打开闪退"问题的诊断版。定位到根因后应移除本文件的机制与相关代码。

## 这次改了什么

1. **原生层打点**：App 启动的每个关键阶段都会写一行日志（在 Flutter 引擎启动之前就工作），即使随后崩溃也能看到"最后走到哪一步"。
2. **崩溃堆栈落盘**：Java 层的未捕获异常会把完整堆栈写到文件。
3. **解锁流程调整**：打开 App 直接进工具箱首页；点「密码库」卡片时才要求输入主密码 / 指纹；解锁后进密码库列表；首页右上角「锁定」会回到首页并清除密钥。

## 构建安装后，如何把崩溃日志发给我

App 崩溃后，日志会写在手机这两个位置（任一处找到即可）：

### 方式 A：公共「下载」目录（推荐，最容易找）

用手机自带**文件管理器** → 进入 **下载（Download）** 目录 → 找到 **RanzhiDiag** 文件夹：

- `diag_log.txt`：启动打点记录（每行显示走到了哪一步）
- `crash_report.txt`：崩溃堆栈（如果崩在 Java 层会生成）

把这两个文件发给我即可。

### 方式 B：应用私有目录

路径：`内部存储/Android/data/com.ranzhi.ranzhi_app/files/diag_log.txt`
（部分文件管理器需开启"显示隐藏文件"才能访问 Android 目录，优先用方式 A）

## 怎么读日志定位问题

看 `diag_log.txt` 的**最后一行**：

| 最后一行停在 | 说明 | 下一步 |
|---|---|---|
| `Application.onCreate 进入` | 崩在 Application 初始化（早于 Activity） | 原生层问题 |
| `MainActivity.onCreate 进入` 之后就没了 | 崩在 `super.onCreate`（主题 / Activity 配置） | 主题或 Manifest 问题 |
| `configureFlutterEngine 进入` 之后就没了 | 崩在 Flutter 引擎 / 插件注册 | 插件 native 库问题（重点怀疑 sqflite_sqlcipher 在 Android 16 的兼容） |
| `MethodChannel 注册完成，即将进入 Dart main()` | 已进 Dart 层，属于 Dart 异常 | 看屏幕红色错误页或 `crash_report.txt` |

> 如果是 native 层崩溃（如 so 库加载失败 / SIGSEGV），Java 层捕获不到，但打点仍能显示"最后走到哪一步"，据此判断。

## 已知高风险点（供参考，非定论）

- **Flutter 3.0.0（2022 年）+ 安卓 16（2025 年）**：版本跨度三年。老 Flutter 引擎在新系统上存在已知的兼容风险。
- **sqflite_sqlcipher 的 native 库（libsqlcipher.so）**：在较新 Android 上加载失败是最常见的"引擎启动期闪退"原因之一。
- 若日志指向上述 native 问题，根本解决是**升级 Flutter 版本**，而非继续打补丁。

## 当前状态

- 代码已改好并通过 `flutter analyze`（0 问题）与 `flutter test`（6 项通过）。
- **未构建、未打 tag、未推送**——等待明确指令。
