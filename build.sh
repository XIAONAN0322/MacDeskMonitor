#!/bin/bash
# Run under the active account, no sudo or network required.
set -eu
if [[ -n "${1:-}" && "$1" != /* ]]; then set -- "$PWD/$1"; fi
cd -P "$(dirname "$0")"
appName="本机监控.app"
out="${1:-$HOME/Applications/$appName}"
if [[ -e "$out" || -L "$out" ]]; then
  echo "已存在 ${out}，请先退出并移走原应用。"
  exit 1
fi
mkdir -p "$(dirname "$out")"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/local-monitor.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
app="$tmp/$appName"
res="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$res"
swiftc -O -target arm64-apple-macos14.0 Metrics.swift Temperature.swift Signals.swift Watch.swift CardSignals.swift SignalPanel.swift Card.swift CardStyles.swift CardGallery.swift Login.swift MemoryProcesses.swift ProcessCPU.swift MemoryLabels.swift MemoryModel.swift MemoryView.swift MemoryPanel.swift Desktop.swift -o "$app/Contents/MacOS/LocalMonitor"
cp LICENSE NOTICE.md Resources/{NodeOutfit-Black.ttf,OFL.txt,Node-LICENSE,Strata-MIT.txt,Monitor.icns} "$res/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.macwinstation.NodeMac</string>
<key>CFBundleName</key><string>本机监控</string>
<key>CFBundleDisplayName</key><string>本机监控</string>
<key>CFBundleExecutable</key><string>LocalMonitor</string>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>15</string>
<key>CFBundleShortVersionString</key><string>1.13</string>
<key>CFBundleIconFile</key><string>Monitor.icns</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ -e "$out" || -L "$out" ]]; then
  echo "构建期间目标路径已出现，停止安装。" >&2
  exit 1
fi
mv -n "$app" "$out"
[[ ! -d "$app" ]] || exit 1
echo "$out"
