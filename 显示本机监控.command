#!/bin/bash
set -eu
app="$HOME/Applications/本机监控.app"
if [[ ! -x "$app/Contents/MacOS/LocalMonitor" ]]; then
    echo "未找到本机监控。请按同目录的说明重新构建。"
    exit 1
fi
exec /usr/bin/open "$app"
