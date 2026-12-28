#!/bin/bash
set -eu
cd -P "$(dirname "$0")"
echo '本机监控 · 正在检查当前版本。旧版将在新版通过校验后退出。'
exec /bin/bash ./install.sh --update
