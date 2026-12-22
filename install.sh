#!/bin/bash
# Install per user. No network, elevated permissions, automatic login or security overrides.
set -euo pipefail
cd -P "$(dirname "$0")"
mode=auto
launch=1
for arg in "$@"; do
    case "$arg" in
        --source) mode=source ;;
        --binary) mode=binary ;;
        --no-open) launch=0 ;;
        *) echo "用法  bash install.sh [--source | --binary] [--no-open]" >&2; exit 2 ;;
    esac
done
fail() { printf '%s\n' "$*" >&2; exit 1; }
[[ $(uname -s) == Darwin ]] || fail '本机监控只支持 macOS。'
[[ $(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || echo 0) == 1 ]] || fail '需要 Apple Silicon 芯片。'
macos=$(/usr/bin/sw_vers -productVersion)
[[ "$macos" =~ ^[0-9]+\. ]] && (( ${macos%%.*} >= 14 )) || fail '需要 macOS 14 或更高版本。'
[[ "$(id -u)" != 0 ]] || fail '请用当前用户运行，无需 sudo。'
[[ "$HOME" == /* && "$HOME" != / ]] || fail '请检查当前用户的主目录。'
app="$HOME/Applications/本机监控.app"
for target in "$app" "$HOME/Applications/Node 本机监控.app" "/Applications/本机监控.app"; do
    [[ ! -e "$target" && ! -L "$target" ]] || fail "已存在 ${target}，已停止以防覆盖。"
done
if [[ "$mode" == auto ]]; then
    if /usr/bin/xcode-select -p >/dev/null 2>&1 && /usr/bin/xcrun --find swiftc >/dev/null 2>&1; then
        mode=source
    else
        mode=binary
    fi
fi
mkdir -p "$HOME/Applications"
temp=$(mktemp -d "$HOME/Applications/.MacDeskMonitor.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
staged="$temp/本机监控.app"
if [[ "$mode" == source ]]; then
    printf '%s\n' '正在运行测试并在本机编译…'
    /bin/bash test.sh
    /bin/bash build.sh "$staged"
else
    printf '%s\n' '正在核验 Apple Silicon 应用压缩包…'
    /usr/bin/shasum -a 256 -c SHA256SUMS
    /usr/bin/ditto -x -k MacDeskMonitor-1.5.1-arm64.zip "$temp"
fi
[[ -d "$staged" && ! -L "$staged" && -x "$staged/Contents/MacOS/LocalMonitor" ]] || fail '应用包不完整。'
/usr/bin/codesign --verify --deep --strict "$staged"
[[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$staged/Contents/Info.plist")" == local.macwinstation.NodeMac ]] || fail '应用标识与预期不符。'
[[ "$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$staged/Contents/Info.plist")" == 1.5.1 ]] || fail '版本与预期不符。'
[[ ! -e "$app" && ! -L "$app" ]] || fail '目标路径已被占用。'
/bin/mv -n "$staged" "$app"
[[ ! -e "$staged" ]] || fail '安装未完成。'
echo "已安装到 $app"
if [[ "$launch" == 1 ]]; then
    /usr/bin/open "$app" || fail '启动未成功。若系统拦截了预编译版，请参阅 README 中的本地构建方法。'
fi
