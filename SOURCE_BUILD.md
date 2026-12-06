# 言易 1.0.3（685）源码与构建

发布仓库：https://github.com/714248411/YanYi-Client

Release 中的 `YanYi-1.0.3-source.zip` 包含本仓库源码，以及 `native-sources/` 下本次使用的 GKME Android、GKME Windows 与 GKMD 源码和许可证。不包含个人配置、聊天记录、签名私钥、编译缓存或 SDK。GitHub 自动生成的 Source code 仅包含本仓库；需要原生 GKME 源码时请下载上述完整源码包。

## 版本和平台

- 言易界面、APK 与 Windows EXE：1.0.3，内部版本 685。
- 原生融合 APK 实际最低版本为 Android 8.0（API 26），包含 ARMv7、ARM64、x86-64。Flutter 外壳中 API 24 的配置不代表最终融合包支持 Android 7。
- Windows 发布目标为 x64。EXE 将文件展开到自身旁边的 YanYi 文件夹后运行。
- Android 包名 `io.github.yanyi.transfer`；更新安装需要沿用原签名身份。仓库不提供签名私钥。

## Flutter 与言易外壳

使用 `.fvmrc` 指定的 Flutter，按根目录 `AGENTS.md` 和 `CONTRIBUTING.md` 安装 Rust、Flutter 和各平台工具链。根目录为 Pub/Cargo workspace。先执行 `flutter pub get`，再在 app 下执行生成代码、`flutter analyze` 和 `flutter test`。

## Android 原生融合

入口为 `support/scripts/compile_android_apk.sh`。先生成 Flutter 的 APK/AOT/资源及匹配的运行库，再由 `prepare_gamepad_android.py` 将言易 Activity、服务、插件与 GKME Android 一起交给 Gradle 编译。脚本固定 GKME 提交 `cd9938e0aeb6fcdbe1b38574ef4cfae3d24462ae`，应用 `gamepad2-android.patch`；不要拿仅含 Flutter 外壳的 APK 代替最终融合包。

完整源码包的 `native-sources/GKME-Android` 是该固定提交的源码，构建时仍由上述脚本在独立 checkout 内应用补丁、生成依赖模块。安装 Android SDK 37、匹配的 NDK 和 Java 21。最终输出位于 `app/build/app/outputs/flutter-apk/yanyi-1.0.3-685*.apk`。无签名配置时会产生 unsigned APK，签名后再交付。

## Windows 原生融合

完整源码包的 `native-sources/GKME-Windows` 已包含 `gamepad2-windows.patch` 的修改；旁边的 `GKMD` 含有 `gamepad2-gkmd.patch` 中的鼠标读取状态改动。若从上游原始提交重新构建，在 GKME-Windows 和 GKMD 目录分别应用对应补丁。上游基线分别为 GKME-Windows `68002f224ab70aa7e9e183858cbe6c50e78dad69`、GKMD `b6164ef161febf43b96032223427ebe60eadb37c`。使用 .NET 10 SDK、Visual Studio C++ 工具链和 Windows SDK，执行：

```text
dotnet publish GKME.csproj -c Release -r win-x64 --self-contained true -p:PublishAot=false -p:PublishTrimmed=false -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:CETCompat=false -o publish
```

将发布目录的 GKME.exe、依赖 DLL、licenses 和 platform-tools 放入 `app/windows/gamepad_host`。ADB 来自 Android SDK platform-tools；保留其许可证。

Flutter 资源中引用的原版 GKME 安装器不属于源码：从 GKME 4.12.0.0 对应发布取得并放到 `app/assets/native_gamepad/GKME_Setup_4.12.0.0_x64.exe`。随后执行 `flutter build windows --release`，它会编译言易原生协助程序与视频编码器，再运行 `python support/scripts/build_windows_portable.py` 生成便携 EXE。

## 验证范围

通用 APK 的架构、包名、版本、签名连续性、资源与 AOT 对应关系应分别核对。原生测试通过 `YANYI_TEST_HOST`、`YANYI_TEST_AVC_HOST` 指向本次产物运行。测试报告随 Release 提供；本机自动化与触摸模拟不等于所有手机实测，也不等于真实跨网测试。
