#!/bin/zsh
# 生成真机 IPA。
#
# 默认（无 Apple 账号登录时）：生成未签名的 IPA，无法直接安装到真机，
#   但可用于分发分析，或在 Xcode 登录账号后重签。
#
# 要生成可安装的 IPA，先在 Xcode → Settings → Accounts 登录你的 Apple ID，
# 然后用一个属于你团队的 bundle ID 调用本脚本，例如：
#   ./archive-ipa.sh com.yourname.privatevault H8L2LPD6T2
#   （H8L2LPD6T2 换成你的实际 Team ID；默认会尝试本机个人团队）

set -e
cd "$(dirname "$0")"

BUNDLE_ID="${1:-}"
TEAM_ID="${2:-}"
# Absolute path: the packaging step changes into $BUILD_DIR/ipa-staging before
# zipping, so relative paths like "../build/..." would resolve one level too deep.
mkdir -p "$(dirname "$0")/../build"
BUILD_DIR="$(cd "$(dirname "$0")/../build" && pwd)"

# 沙箱环境所需开关（见 build-local.sh 说明）
COMMON_OPTS=(
  -IDEPackageSupportDisableManifestSandbox=1
  ENABLE_USER_SCRIPT_SANDBOXING=NO
  OTHER_SWIFT_FLAGS='$(inherited) -disable-sandbox'
  IPHONEOS_DEPLOYMENT_TARGET=17.0
)

SIGN_OPTS=(CODE_SIGNING_ALLOWED=NO)
ARCHIVE_SUFFIX="unsigned"
if [ -n "$TEAM_ID" ] && [ -n "$BUNDLE_ID" ]; then
  SIGN_OPTS=(
    CODE_SIGNING_ALLOWED=YES
    CODE_SIGN_STYLE=Automatic
    DEVELOPMENT_TEAM="$TEAM_ID"
    PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID"
    -allowProvisioningUpdates
  )
  ARCHIVE_SUFFIX="signed"
fi

ARCHIVE="$BUILD_DIR/PrivateVault-$ARCHIVE_SUFFIX.xcarchive"
IPA="$BUILD_DIR/PrivateVault-$ARCHIVE_SUFFIX.ipa"
mkdir -p "$BUILD_DIR"

echo ">>> Archive ($ARCHIVE_SUFFIX) ..."
xcodebuild archive \
  -project PrivateVault.xcodeproj \
  -scheme PrivateVault \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  "${COMMON_OPTS[@]}" \
  "${SIGN_OPTS[@]}"

echo ">>> 封装 IPA ..."
APP="$ARCHIVE/Products/Applications/PrivateVault.app"
STAGING="$(mktemp -d "$BUILD_DIR/ipa-staging.XXXXXX")"
TMP_IPA="$BUILD_DIR/.PrivateVault-$ARCHIVE_SUFFIX.tmp.ipa"
mkdir -p "$STAGING/Payload"
cp -R "$APP" "$STAGING/Payload/"
(cd "$STAGING" && zip -q -r "$TMP_IPA" Payload -x '*.DS_Store')
mv -f "$TMP_IPA" "$IPA"

echo ">>> 完成: $IPA"
ls -lh "$IPA"
