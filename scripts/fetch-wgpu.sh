#!/bin/sh
# Downloads the pinned wgpu-native release for one platform, checks it, unpacks it into DIR and
# writes DIR/bin/cc, a compiler wrapper for BLOOD_CC. Blood refuses headers outside a short list of
# places; DIR/include is on it only when the compiler is in DIR/bin.
#
# Usage: scripts/fetch-wgpu.sh linux-x86_64|linux-aarch64 DIR
#   WTDU_DEV_RPATH=1 also lets what is built find the library in DIR/lib (for `blood test`,
#                    never for a release build)
#   WGPU_CLANG   the clang the wrapper runs (default: clang-19 if present, else clang)
set -eu

VERSION=v29.0.1.1
suffix=${1:?platform}
dir=${2:?directory}
case "$suffix" in
    linux-x86_64) asset=wgpu-linux-x86_64-release.zip
        sum=95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a ;;
    linux-aarch64) asset=wgpu-linux-aarch64-release.zip
        sum=015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a ;;
    *) echo "fetch-wgpu: nothing is bundled for '$suffix'" >&2; exit 1 ;;
esac

mkdir -p "$dir"
dir=$(cd "$dir" && pwd)
curl -fsSL --retry 3 -o "$dir/$asset" "https://github.com/gfx-rs/wgpu-native/releases/download/$VERSION/$asset"
if command -v sha256sum >/dev/null 2>&1; then got=$(sha256sum "$dir/$asset"); else got=$(shasum -a 256 "$dir/$asset"); fi
if [ "${got%% *}" != "$sum" ]; then
    echo "fetch-wgpu: checksum mismatch for $asset" >&2
    exit 1
fi
unzip -oq "$dir/$asset" -d "$dir"

clang=${WGPU_CLANG:-}
if [ -z "$clang" ]; then
    clang=clang
    if command -v clang-19 >/dev/null 2>&1; then clang=clang-19; fi
fi
# Inline asm and lld: Blood turns inline assembly off for fetched packages, but ui 0.0.23
# names its system libraries with it (.deplibs records, which lld reads). See docs/BLOOD_NOTES.md.
ld=-fuse-ld=lld
if command -v ld.lld-19 >/dev/null 2>&1; then ld=-fuse-ld=$(command -v ld.lld-19); fi
# $ORIGIN: the program finds libwgpu_native.so next to itself, with no LD_LIBRARY_PATH.
dev=
if [ -n "${WTDU_DEV_RPATH:-}" ]; then dev=-Wl,-rpath,$dir/lib; fi
mkdir -p "$dir/bin"
cat > "$dir/bin/cc" <<WRAPPER
#!/bin/sh
for a in "\$@"; do
    shift
    [ "\$a" != -fno-gnu-inline-asm ] || a=-fgnu-inline-asm
    set -- "\$@" "\$a"
done
exec $clang -DUI_LINUX_HAS_WGPU=1 -I"$dir/include" -L"$dir/lib" -Wl,-rpath,'\$ORIGIN' $dev $ld "\$@"
WRAPPER
chmod 755 "$dir/bin/cc"
echo "wgpu-native $VERSION in $dir"
