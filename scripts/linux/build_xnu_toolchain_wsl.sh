#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="/mnt/m/jinxuemeng-fndrive/codex/pad2macos"
LOG="${REPO_ROOT}/logs/wsl_build_xnu_toolchain.log"
STAGE="${HOME}/lenovo-appleos-work/unixnu-main"

mkdir -p "$(dirname "$LOG")" "${HOME}/lenovo-appleos-work"
exec > >(tee "$LOG") 2>&1

echo "=== [1/2] Stage pure-LF UniXNU main tree in WSL2 ext4 ==="
rm -rf "$STAGE"
git -c core.autocrlf=false clone --quiet "${REPO_ROOT}/upstream/UniXNU" "$STAGE"

echo "=== [2/2] Run UniXNU setup-toolchain.py -> /opt/unixnu-linux (-j4) ==="
export TMPDIR="/var/tmp"
python3 "$STAGE/scripts/linux/setup-toolchain.py" /opt/unixnu-linux -j4

echo "=== Verification ==="
ls -la /opt/unixnu-linux/llvm/bin/clang \
       /opt/unixnu-linux/CommandLineTools/usr/bin/ld \
       /opt/unixnu-linux/CommandLineTools/usr/libexec/migcom \
       /opt/unixnu-linux/XcodeDefault.xctoolchain/usr/bin/iig \
       /opt/unixnu-linux/bin/lzfse
/opt/unixnu-linux/llvm/bin/clang --version | head -2
echo "=== XNU LINUX TOOLCHAIN READY ==="
