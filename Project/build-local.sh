#!/bin/zsh
# 在受沙箱限制的执行环境中编译 PrivateVault（iOS 模拟器）
#
# 背景：macOS 26 不支持嵌套 Seatbelt 沙箱。SwiftPM 解析 manifest 和 swiftc
# 加载 SwiftUI 宏插件时都会各自启动 sandbox-exec，在外层沙箱内会被内核拒绝
# (sandbox_apply: Operation not permitted)。以下开关分别关掉这两层嵌套沙箱。

set -e
cd "$(dirname "$0")"

xcodebuild build \
  -project PrivateVault.xcodeproj \
  -scheme PrivateVault \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -IDEPackageSupportDisableManifestSandbox=1 \
  ENABLE_USER_SCRIPT_SANDBOXING=NO \
  CODE_SIGNING_ALLOWED=NO \
  OTHER_SWIFT_FLAGS='$(inherited) -disable-sandbox' \
  IPHONEOS_DEPLOYMENT_TARGET=17.0 \
  "$@"
