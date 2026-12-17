#!/bin/bash
set -euo pipefail
developer=$(python3 - <<'PY'
import glob, re
paths = {}
for path in glob.glob('/Applications/Xcode_26*.app'):
    match = re.fullmatch(r'/Applications/Xcode_(26(?:[.]\d+)*)[.]app', path)
    if match:
        paths[tuple(map(int, match[1].split('.')))] = path
if not paths:
    raise SystemExit('No stable Xcode 26 installation available')
print(paths[max(paths)] + '/Contents/Developer')
PY
)
echo "DEVELOPER_DIR=$developer" >> "$GITHUB_ENV"
DEVELOPER_DIR="$developer" xcodebuild -version
