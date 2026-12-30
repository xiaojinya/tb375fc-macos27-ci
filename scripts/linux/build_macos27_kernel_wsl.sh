#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="/mnt/m/jinxuemeng-fndrive/codex/pad2macos"
LOG="${REPO_ROOT}/logs/wsl_build_macos27_kernel.log"
ART="${REPO_ROOT}/artifacts"
WORK="${HOME}/lenovo-appleos-work/macos27-build"
TOOLCHAIN="/opt/unixnu-linux"

mkdir -p "$(dirname "$LOG")" "$ART"
exec > >(tee "$LOG") 2>&1

export UNIXNU_TOOLCHAIN="$TOOLCHAIN"
export PATH="${TOOLCHAIN}/bin:${TOOLCHAIN}/CommandLineTools/usr/bin:${TOOLCHAIN}/XcodeDefault.xctoolchain/usr/bin:${PATH}"

echo "=== [1/5] Stage pure-LF UniXNU main + TB375FC macOS 27.3 device overlay ==="
rm -rf "$WORK"
mkdir -p "$WORK"
git -c core.autocrlf=false clone --quiet "${REPO_ROOT}/upstream/UniXNU" "$WORK/framework"
git -c core.autocrlf=false clone --quiet "${REPO_ROOT}/forks/sdljwk-tb375fc-unixnu-ci" "$WORK/device"

# Switch device board.toml to pure macOS 27.3 (26C5035r)
python3 - "$WORK/device/board.toml" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
s = s.replace('os_profile = "ipados-27.0.1-24A446"', 'os_profile = "macos-27.3-26C5035r"')
s = s.replace('"os:configs/ipados.config"', '"os:configs/macos.config"')
# Avoid ipados-specific device patch series on first clean macOS 27.3 kernel baseline
s = s.replace(', "device:patches/xnu-12377/series"', '')
# Start with clean core archives for macOS 27.3 kernel link verification
s = s.replace(
    '"build-tb375fc-stubs.py", "build-tb375fc-storage.py",\n            "build-tb375fc-desktop-drivers.py",\n            ',
    ''
)
p.write_text(s)
print("Updated board.toml for pure macOS 27.3 (26C5035r)")
PY

# Use clean macOS 27.3 defconfig without ipados stub archives
cat > "$WORK/device/configs/tb375fc_macos27_defconfig" <<'EOF'
CONFIG_XNU_CRYPTO_BOOTSTRAP="source"
CONFIG_XNU_BUILD_ARCHIVES=y
CONFIG_XNU_SOURCE_CORECRYPTO14=y
CONFIG_XNU_SOURCE_PTHREAD=y
CONFIG_XNU_ARM_DT_PLATFORM=y
CONFIG_XNU_ARMCPU=y
CONFIG_XNU_NATIVE_ARCH_TIMER=y
CONFIG_XNU_NATIVE_PAN=y
CONFIG_XNU_ARMVIRT_PLATFORM=n
CONFIG_XNU_KERNEL_CHAINED_FIXUPS=y
EOF

cd "$WORK/framework"
git remote set-url origin https://github.com/UniXNU/UniXNU.git

echo "=== [2/5] Configure UniXNU for TB375FC + macOS 27.3 (26C5035r) ==="
export UNIXNU_DEVICE="$WORK/device"
./unixnu defconfig --os macos-27 tb375fc_macos27_defconfig
./unixnu status --os macos-27

echo "=== [3/5] Fetch macOS 27.3 (26C5035r) IPSW kernel components (HTTP Range) ==="
./unixnu ipsw --os macos-27 info
./unixnu ipsw --os macos-27 fetch

echo "=== [4/5] Fetch submodules/sources & assemble build tree ==="
./unixnu fetch --os macos-27
./unixnu tree --os macos-27

echo "=== [5/5] Build macOS 27.3 (26C5035r) arm64e XNU kernel (-j4) ==="
./unixnu build --os macos-27 -j4 kernel

echo "=== Export kernel artifacts ==="
KOUT="$(find "$WORK/framework/out" -type f \( -name 'kernel.macho' -o -name 'mach.development.*' \) 2>/dev/null || true)"
echo "$KOUT"
for f in $KOUT; do
  base="$(basename "$f")"
  cp "$f" "$ART/tb375fc-macos27-${base}"
  sha256sum "$ART/tb375fc-macos27-${base}"
done
echo "=== MACOS 27.3 XNU KERNEL BUILD COMPLETE ==="
