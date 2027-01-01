#!/usr/bin/env bash
set -euo pipefail

# Run from the pinned UniXNU checkout on the macOS runner.
export UNIXNU_XNU_TAG=xnu-12377.121.6
export UNIXNU_XNU_COMMIT=ac9718fb1af618d5ce8678d0dc6e8a58f252216f
export UNIXNU_DRIVERKIT_TAG="$UNIXNU_XNU_TAG"
export UNIXNU_XNU_DARWIN=25.5.0
export UNIXNU_XNU_VERSION=12377.121.6
export UNIXNU_XNU_ARCH=arm64e
export UNIXNU_XNU_TARGET=macosx
export UNIXNU_IOS_VERSION=27.0
export UNIXNU_LIBPLATFORM_TAG=libplatform-375.120.2
export UNIXNU_LIBDISPATCH_TAG=libdispatch-1542.100.32
export UNIXNU_AVAILABILITYVERSIONS_TAG=AvailabilityVersions-157.2
export XNU_BOOTSTRAP=1
export XNU_BOOT_PROGRESS=0
export JOBS="$(sysctl -n hw.logicalcpu)"

mkdir -p refer .cache
git clone --depth 1 --branch "$UNIXNU_XNU_TAG" https://github.com/apple-oss-distributions/xnu.git refer/xnu
test "$(git -C refer/xnu rev-parse HEAD)" = "$UNIXNU_XNU_COMMIT"
git clone --shared refer/xnu .cache/xnu-work

# Use Apple's VMAPPLE configuration to obtain a compiler record. These patches
# provide build flag propagation, a local SDK root and public header inputs.
patches="$PWD/patches/xnu-12377"
for patch in local-availability cxx-flag-dependencies external-archive-dependencies kernel-sdk-root optional-kernel-support-archive; do
    git -C .cache/xnu-work apply "$patches/$patch.patch"
done
for patch in public-entitlements-header public-entitlements-v2-header; do
    git -C .cache/xnu-work apply --include='EXTERNAL_HEADERS/*' "$patches/$patch.patch"
done
export UNIXNU_PATCH_LIST="$PWD/.cache/display-compile-patches"
touch "$UNIXNU_PATCH_LIST"

# Keep the upstream runner's SDK/header setup and use the public Apple machine
# configuration for this compile test.
sed -e 's/BCM2837/VMAPPLE/g' -e 's/bcm2837/vmapple/g' \
    -e 's/ -Wno-unnecessary-virtual-specifier//g' \
    scripts/build-xnu-4k-baseline.sh > scripts/.display-xnu-baseline.sh

record=build/xnu/ios-obj/DEVELOPMENT_ARM64_VMAPPLE/iokit/DEVELOPMENT/IOPlatformExpert.cpo.json
set +e
bash scripts/.display-xnu-baseline.sh
status=$?
set -e
if [[ ! -s "$record" ]]; then
    printf 'Missing compile record %s (bootstrap exit %s)\n' "$record" "$status" >&2
    exit 1
fi
printf 'Using compile record %s (bootstrap exit %s)\n' "$record" "$status"
git submodule update --init --depth 1 drivers/GopFramebuffer
