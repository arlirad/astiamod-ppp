#!/bin/sh
set -eu

source_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
repo=$(CDPATH='' cd -- "$source_dir/.." && pwd)
root=${ASTIA_KERNEL_SOURCE_DIR:-$repo/../astiakrn}
build=${PPP_QEMU_BUILD:-$repo/build-qemu-ppp}
case "$build" in
    /*) ;;
    *) build=$root/$build ;;
esac
artifact_build=${ASTIA_TEST_BUILD:-$build}
case "$artifact_build" in
    /*) ;;
    *) artifact_build=$root/$artifact_build ;;
esac
artifacts=${ASTIA_TEST_ARTIFACTS:-$build}
case "$artifacts" in
    /*) ;;
    *) artifacts=$root/$artifacts ;;
esac
. "$root/modules/kernel-image.sh"
log=${PPP_LOG:-${TMPDIR:-/tmp}/astia-ppp-load.log}
qemu=${QEMU:-qemu-system-x86_64}
timeout_seconds=${PPP_TIMEOUT:-30}
staging=${artifacts}/ppp-initrd
initrd=${artifacts}/ppp-initrd.cpio

if [ -z "${ASTIA_TEST_BUILD:-}" ]; then
    cmake -S "$root" -B "$build" -DARCH=x86_64 -DPLATFORM=virt -DBOOT=virt \
        -DASTIA_EXTERNAL_MODULE_REPOS="$repo" \
        -DASTIA_RUNTIME_SKIP_LIFECYCLE=ON
    cmake --build "$build" --target astiakrn_runtime ppp_module
    kernel=$(astia_kernel_image "$build" astiakrn_runtime)
else
    cmake --build "$artifact_build" --target astiakrn_module_runtime ppp_module
    kernel=$(astia_kernel_image "$artifact_build" astiakrn_module_runtime)
fi

rm -rf "$staging"
mkdir -p "$staging/mod" "$staging/tmp" "$staging/dev"
module=$(find "$artifact_build/modules/ppp" -name "ppp.km" -print -quit)
test -n "$module"
cp "$module" "$staging/mod/ppp.km"
(cd "$staging" && find mod tmp dev -print | cpio -o -H newc > "$initrd")

set +e
timeout "$timeout_seconds" "$qemu" \
    -machine q35 -m 128M -kernel "$kernel" \
    -initrd "$initrd" -serial "file:$log" -display none -monitor none \
    -device isa-debug-exit -no-reboot
status=$?
set -e

cat "$log"
test "$status" -eq 1
sh "$root/modules/assert-module-load.sh" "$log" mod/ppp.km
grep -qF 'ppp: ready' "$log"
