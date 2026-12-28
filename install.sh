#!/bin/bash
# No network, elevated privileges, login-item changes or system security overrides.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd -P "$(dirname "$0")"
version=1.14
build=16
identifier=local.macwinstation.NodeMac
payload="$PWD"
if [[ -d "$PWD/文件" ]]; then payload="$PWD/文件"; fi
sourceDir="$payload"
if [[ -d "$payload/源码" ]]; then sourceDir="$payload/源码"; fi
mode=auto
action=auto
launch=1
fail() { printf '本机监控  %s\n' "$*" >&2; exit 1; }
for arg in "$@"; do
    case "$arg" in
        --source) mode=source ;;
        --binary) mode=binary ;;
        --update) [[ "$action" == auto ]] || fail '请只选择一种操作。'; action=update ;;
        --rollback) [[ "$action" == auto ]] || fail '请只选择一种操作。'; action=rollback ;;
        --no-open) launch=0 ;;
        *) fail '用法  bash install.sh [--update | --rollback] [--binary | --source] [--no-open]' ;;
    esac
done
[[ $(uname -s) == Darwin && $(sysctl -n hw.optional.arm64 2>/dev/null || true) == 1 ]] || fail '仅适用于 Apple Silicon Mac。'
os=$(sw_vers -productVersion)
[[ "$os" =~ ^[0-9]+\. ]] && (( ${os%%.*} >= 14 )) || fail '需要 macOS 14 或更高版本。'
[[ $(id -u) != 0 && "$HOME" == /* && "$HOME" != / ]] || fail '请以普通用户身份安装，无需 sudo。'
apps="$HOME/Applications"
app="$apps/本机监控.app"
bin="$app/Contents/MacOS/LocalMonitor"
backups="$HOME/Library/Application Support/MacDeskMonitor/Backups"
lock="$apps/.MacDeskMonitor.install-lock"
for other in "$apps/Node 本机监控.app" "/Applications/本机监控.app"; do
    [[ ! -e "$other" && ! -L "$other" ]] || fail "检测到另一安装位置 ${other}，已停止以避免重复安装。"
done
mkdir -p "$apps"
[[ -O "$apps" && ! -L "$apps" ]] || fail '请检查个人应用目录。'
mkdir -m 700 "$lock" 2>/dev/null || fail '已有安装正在进行。若前次异常中断，请先检查个人应用目录中的 .MacDeskMonitor.install-lock。'
temp=''
saved=''
wasRunning=0
swapping=0
success=0
installed=0
getInfo() { plutil -extract "$2" raw -o - "$1/Contents/Info.plist"; }
validApp() {
    local x="$1"
    [[ -d "$x" && ! -L "$x" && -O "$x" && ! -L "$x/Contents" && ! -L "$x/Contents/MacOS" &&
       -x "$x/Contents/MacOS/LocalMonitor" && ! -L "$x/Contents/MacOS/LocalMonitor" &&
       $(getInfo "$x" CFBundleIdentifier) == "$identifier" && $(getInfo "$x" CFBundleExecutable) == LocalMonitor ]] &&
    codesign --verify --deep --strict "$x"
}
# A name match alone must never cause a process to be stopped.
running() {
    local pid
    for pid in $(pgrep -u "$(id -u)" -x LocalMonitor || true); do
        if [[ "$(ps -ww -p "$pid" -o comm= 2>/dev/null || true)" == "$bin" ]]; then
            echo "$pid"
        fi
    done
}
stopMonitor() {
    local pid i
    for pid in $(running); do
        [[ "$(ps -ww -p "$pid" -o comm=)" == "$bin" ]] || return 1
        kill -TERM "$pid" || return 1
    done
    for i in {1..30}; do
        [[ -z "$(running)" ]] && return 0
        sleep 0.15
    done
    return 1
}
startMonitor() {
    local i
    open -g "$app" || return 1
    for i in {1..40}; do
        if [[ -n "$(running)" ]]; then
            sleep 1
            [[ -n "$(running)" ]] && return 0
        fi
        sleep 0.2
    done
    return 1
}
cleanup() {
    local code=$?
    trap - EXIT INT TERM HUP
    set +e
    if [[ "$success" == 0 && "$swapping" == 1 ]]; then
        if [[ "$installed" == 1 && -d "$app" && ! -L "$app" ]]; then
            stopMonitor && mv -n "$app" "$temp/failed.app"
        fi
        if [[ -n "$saved" && -d "$saved" && ! -e "$app" && ! -L "$app" ]]; then
            mv -n "$saved" "$app"
            if [[ ! -e "$saved" && -d "$app" ]]; then echo '已恢复旧版。'; fi
        fi
        if [[ -n "$saved" && -d "$saved" ]]; then echo "已保留原应用，请检查 $saved" >&2
        elif [[ "$wasRunning" == 1 && -d "$app" && -z "$(running)" ]]; then open -g "$app"; fi
    fi
    if [[ -n "$temp" && -d "$temp" ]]; then rm -rf "$temp"; fi
    rmdir "$lock"
    exit "$code"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
old=''
if [[ -e "$app" || -L "$app" ]]; then
    validApp "$app" || fail '同名项目无法确认身份或签名，未替换。'
    old=$(getInfo "$app" CFBundleShortVersionString)
    oldBuild=$(getInfo "$app" CFBundleVersion)
    [[ "$oldBuild" =~ ^[0-9]{1,8}$ && "$old" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || fail '旧版版本号无法识别。'
    if [[ "$action" == rollback ]]; then
        [[ "$old" == "$version" && "$oldBuild" == "$build" ]] || fail '仅可撤销本升级包安装的版本。'
    elif [[ "$old" == "$version" && "$oldBuild" == "$build" ]]; then
        echo "当前已是 ${version}，设置不变。"
        if [[ "$launch" == 1 && -z "$(running)" ]]; then startMonitor || fail '无法启动，请检查系统提示。'; fi
        exit 0
    else
        # Default and --update share one install path for new and existing users.
        (( 10#$oldBuild < build )) || fail '检测到更高或冲突的构建版本，已停止。'
    fi
elif [[ "$action" == rollback ]]; then
    fail '找不到可撤销的安装。'
fi
temp=$(mktemp -d "$apps/.MacDeskMonitor.XXXXXXXX")
staged="$temp/本机监控.app"
if [[ "$action" == rollback ]]; then
    pointer="$backups/last-$build"
    [[ -f "$pointer" && ! -L "$pointer" && -O "$pointer" ]] || fail '没有本版本的旧版备份。'
    folder=$(cat "$pointer")
    [[ "$folder" =~ ^upgrade-[a-zA-Z0-9]{8}$ ]] || fail '备份索引无效。'
    prior="$backups/$folder/previous.app.backup"
    [[ -d "$prior" && ! -L "$prior" && -O "$prior" ]] || fail '找不到旧版备份。'
    ditto "$prior" "$staged"
else
    if [[ "$mode" == auto ]]; then
        if [[ -f "$payload/MacDeskMonitor-$version-arm64.zip" ]]; then
            mode=binary
        elif xcode-select -p >/dev/null 2>&1 && xcrun --find swiftc >/dev/null 2>&1 && [[ -f "$sourceDir/build.sh" ]]; then
            mode=source
        else
            mode=binary
        fi
    fi
    if [[ "$mode" == source ]]; then
        echo '正在测试并编译，已安装的应用可继续使用…'
        /bin/bash "$sourceDir/test.sh"
        /bin/bash "$sourceDir/build.sh" "$staged"
    else
        echo '正在校验应用包…'
        package="MacDeskMonitor-$version-arm64.zip"
        [[ -f "$payload/$package" && ! -L "$payload/$package" && -f "$payload/SHA256SUMS" ]] || fail '请下载并完整解压升级包，或用 --source 本机编译。'
        expected=$(awk -v file="$package" '$2==file {print $1}' "$payload/SHA256SUMS")
        [[ "$expected" =~ ^[a-f0-9]{64}$ && $(shasum -a 256 "$payload/$package" | cut -c1-64) == "$expected" ]] || fail '压缩包校验失败，未动旧版。'
        ditto -x -k "$payload/$package" "$temp"
    fi
fi
validApp "$staged" || fail '新应用未通过完整性检查。'
new=$(getInfo "$staged" CFBundleShortVersionString)
newBuild=$(getInfo "$staged" CFBundleVersion)
if [[ "$action" == rollback ]]; then
    [[ "$newBuild" =~ ^[0-9]{1,8}$ ]] && (( 10#$newBuild < build )) || fail '备份并非旧版。'
else
    [[ "$new" == "$version" && "$newBuild" == "$build" ]] || fail '安装包版本不匹配。'
fi
if [[ -n "$old" ]]; then
    validApp "$app" && [[ $(getInfo "$app" CFBundleVersion) == "$oldBuild" ]] || fail '安装期间旧应用已变化。'
    if [[ -n "$(running)" ]]; then
        [[ "$launch" == 1 ]] || fail '使用 --no-open 时，请先退出本机监控。'
        wasRunning=1
    fi
    mkdir -p "$backups"
    [[ ! -L "$backups" && -O "$backups" ]] || fail '请检查备份目录。'
    folderPath=$(mktemp -d "$backups/upgrade-XXXXXXXX")
    saved="$folderPath/previous.app.backup"
    echo "准备从 $old 切换到 ${new}，保留偏好与登录项。"
    swapping=1
    stopMonitor || fail '旧版尚未退出，已停止升级。'
    mv -n "$app" "$saved"
    [[ -d "$saved" && ! -e "$app" ]] || fail '未能备份旧版。'
fi
[[ ! -e "$app" && ! -L "$app" ]] || fail '安装位置已被占用。'
swapping=1
mv -n "$staged" "$app"
[[ ! -e "$staged" ]] || fail '安装未完成。'
installed=1
validApp "$app" || fail '安装后校验失败。'
if [[ "$launch" == 1 ]]; then
    startMonitor || fail '启动失败。若 macOS 拦截了应用，可用 --source 编译安装，无需关闭安全检查。'
fi
if [[ -n "$old" && "$action" != rollback ]]; then
    printf '%s\n' "${folderPath##*/}" > "$folderPath/index"
    mv -f "$folderPath/index" "$backups/last-$build"
fi
success=1
echo "本机监控 $new 已安装到 $app"
if [[ -n "$saved" ]]; then echo "旧版备份保存在 $saved"; fi
