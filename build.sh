#!/bin/bash
# Mesa の panfrost (kbase) を Android (arm64、API 28 の emutls) 向けに組み、配布の zip を作る。
#   使い方: NDK=<Android NDK r30 の場所> [LLVM=/usr/lib/llvm-22] ./build.sh [<作業の場所> [<出力の場所>]]
#   要るもの: LLVM 22 (llvm-config・clang の lib)、libclc 22、LLVMSPIRVLib 22、meson・ninja、python3 の mako・yaml・packaging、
#            bison・flex、patchelf、zip、git、pkg-config
# 1. 元 (config.sh の MESA_REPO の MESA_COMMIT) を取り、patches/ を当てる
# 2. PC 用の道具 (mesa_clc・vtn_bindgen2・panfrost_compile) を PC の LLVM で組む (panfrost のシェーダーの事前コンパイル用)
# 3. 端末用に組む (gallium は panfrost だけ、EGL は surfaceless、LLVM は使わない)
# 4. strip して libEGL_panfrost.so・libgallium_panfrost.so の名前にし、zip にまとめる
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/config.sh"
# 試しの組み (workflow_dispatch・Hangover の scripts/panfrost-sync.sh) は版を上書きできる
VERSION=${PANFROST_VERSION:-$VERSION}
W=$(realpath -m "${1:-$HERE/work}")
O=$(realpath -m "${2:-$HERE/dist}")
: "${NDK:?NDK に Android NDK (r30) の場所を入れてください}"
LLVM=${LLVM:-/usr/lib/llvm-22}
NDK_BIN=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin
CCACHE=$(command -v ccache || true)
S=$W/mesa
HB=$W/build-host
AB=$W/build-android
mkdir -p "$W" "$O"

# --- 1. 元とパッチ ---
if [ ! -d "$S/.git" ]; then
    git init -q "$S"
    git -C "$S" remote add origin "$MESA_REPO"
fi
if ! git -C "$S" rev-parse -q --verify "$MESA_COMMIT^{commit}" >/dev/null; then
    git -C "$S" fetch -q --depth 1 origin "$MESA_COMMIT"
fi
# 作業の場所の写しは、このスクリプトだけが使う。毎回元の commit に戻してパッチを当て直す
git -C "$S" am --abort >/dev/null 2>&1 || true
git -C "$S" checkout -q -f --detach "$MESA_COMMIT"
git -C "$S" -c user.name=build -c user.email=build@localhost am -q "$HERE"/patches/*.patch
SRC_REV=$(git -C "$S" rev-parse HEAD)

# --- 2. PC 用の道具 ---
cat > "$W/host-native.ini" <<NAT
[binaries]
llvm-config = '$LLVM/bin/llvm-config'
NAT
if [ ! -f "$HB/build.ninja" ]; then
    meson setup "$HB" "$S" --native-file "$W/host-native.ini" \
        -Dbuildtype=debugoptimized \
        -Dmesa-clc=enabled -Dprecomp-compiler=enabled \
        -Dgallium-drivers=panfrost -Dvulkan-drivers= -Dplatforms= -Dllvm=enabled \
        -Dopengl=false -Dgles1=disabled -Dgles2=disabled -Degl=disabled -Dglx=disabled -Dgbm=disabled \
        -Dtools= -Dvideo-codecs= \
        -Dallow-fallback-for=libdrm --force-fallback-for=libdrm,expat,zlib \
        -Dlibdrm:default_library=static
fi
ninja -C "$HB" src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/panfrost/clc/panfrost_compile
mkdir -p "$HB/bin"
cp "$HB/src/compiler/clc/mesa_clc" "$HB/src/compiler/spirv/vtn_bindgen2" "$HB/src/panfrost/clc/panfrost_compile" "$HB/bin/"

# --- 3. 端末用 ---
CC1="$NDK_BIN/aarch64-linux-android$ANDROID_API-clang"
mkdir -p "$AB/pkgconfig-empty"
WRAP=${CCACHE:+"'$CCACHE', "}
cat > "$W/android-cross.ini" <<CROSS
[binaries]
c = [$WRAP'$CC1']
cpp = [$WRAP'$CC1++']
ar = '$NDK_BIN/llvm-ar'
strip = '$NDK_BIN/llvm-strip'
pkg-config = 'pkg-config'

[properties]
pkg_config_libdir = ['$AB/pkgconfig-empty']

[built-in options]
c_args = ['-I$S/include/android_stub']
cpp_args = ['-I$S/include/android_stub']
c_link_args = ['-llog', '-lsync', '-lnativewindow']
cpp_link_args = ['-llog', '-lsync', '-lnativewindow', '-static-libstdc++']

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8'
endian = 'little'
CROSS
if [ ! -f "$AB/build.ninja" ]; then
    PATH="$HB/bin:$PATH" meson setup "$AB" "$S" --cross-file "$W/android-cross.ini" \
        -Dbuildtype=debugoptimized -Db_ndebug=true \
        -Dplatforms= -Degl-native-platform=surfaceless -Dplatform-sdk-version=$ANDROID_API \
        -Dandroid-libbacktrace=disabled \
        -Dgallium-drivers=panfrost -Dvulkan-drivers= -Dvulkan-layers= -Dtools= -Dvideo-codecs= \
        -Degl=enabled -Dopengl=true -Dgles1=disabled -Dgles2=enabled -Dglx=disabled -Dgbm=disabled \
        -Degl-lib-suffix=_mesa -Dgles-lib-suffix=_mesa \
        -Dgallium-nine=true -Dgallium-d3d11=true -Dgallium-d3d12fe=true \
        -Dmesa-clc=system -Dprecomp-compiler=system \
        -Dllvm=disabled -Dzstd=disabled -Dlmsensors=disabled -Dperfetto=false -Dxmlconfig=disabled \
        -Dvalgrind=disabled -Dlibunwind=disabled \
        -Dallow-fallback-for=libdrm,perfetto --force-fallback-for=expat,libdrm,zlib \
        -Dlibdrm:default_library=static -Dexpat:default_library=static -Dzlib:default_library=static
fi
PATH="$HB/bin:$PATH" ninja -C "$AB"

# --- 4. まとめ ---
NAME=mesa-panfrost-kbase-$VERSION
D=$W/$NAME
rm -rf "$D"
mkdir -p "$D"
G=$(cd "$AB/src/gallium/targets/dri" && ls libgallium-*.so)
"$NDK_BIN/llvm-strip" --strip-unneeded -o "$D/libEGL_panfrost.so" "$AB/src/egl/libEGL_mesa.so"
"$NDK_BIN/llvm-strip" --strip-unneeded -o "$D/libgallium_panfrost.so" "$AB/src/gallium/targets/dri/$G"
# Hangover の Mesa (libEGL_mesa.so・libgallium_mesa.so) と名前を分ける。
# 部品の置き場 (アプリのデータ) から読むので、libgallium は libEGL と同じ場所を探す ($ORIGIN の DT_RUNPATH)
patchelf --set-soname libEGL_panfrost.so --replace-needed "$G" libgallium_panfrost.so "$D/libEGL_panfrost.so"
patchelf --set-rpath '$ORIGIN' "$D/libEGL_panfrost.so"
patchelf --set-soname libgallium_panfrost.so "$D/libgallium_panfrost.so"
# Gallium Nine (d3dadapter9) と D3D10/11 の frontend (d3d11): Wine の d3d9nine・d3d11gallium が読む。panfrost を中に持つ
"$NDK_BIN/llvm-strip" --strip-unneeded -o "$D/libd3dadapter9_panfrost.so" "$AB/src/gallium/targets/d3dadapter9/d3dadapter9.so"
"$NDK_BIN/llvm-strip" --strip-unneeded -o "$D/libd3d11_panfrost.so" "$AB/src/gallium/targets/d3d11/d3d11.so"
patchelf --set-soname libd3dadapter9_panfrost.so "$D/libd3dadapter9_panfrost.so"
patchelf --set-soname libd3d11_panfrost.so "$D/libd3d11_panfrost.so"
cp "$S/docs/license.rst" "$D/LICENSE-mesa.rst"
# 第三者のコードの表示 (MIT・BSD-3-Clause は、配る物に著作権の表示とライセンスの文を添える)。
# libd3d11_panfrost.so は D3D10/11 の dxbc-spirv、D3D12 の dxil-spirv (と、その中の bc-decoder・glslang の SPIR-V の builder・
# SPIR-V の headers) を含む。LICENSE のファイルが無いものは、源の頭の注釈 (ライセンスの文) をそのまま写す。
F=$S/src/gallium/frontends
head_comment() { awk 'NR == 1 || /^[[:space:]]*(\/\/|\/\*|\*|\*\*)/ || /^[[:space:]]*$/ { print; next } { exit }' "$1"; }
{
    echo "Third-party notices for libd3d11_panfrost.so (the Direct3D 10/11 and 12 frontends)."
    echo "Mesa itself (all four libraries) is under the licenses in LICENSE-mesa.rst."
    for e in "file:d3d11/dxbc-spirv/LICENSE:dxbc-spirv (Direct3D 10/11 shaders)" \
             "head:d3d11/dxbc-spirv/spirv-headers/spirv.hpp:SPIR-V headers (in dxbc-spirv)" \
             "file:d3d12fe/dxil-spirv/LICENSE.MIT:dxil-spirv (Direct3D 12 shaders)" \
             "file:d3d12fe/dxil-spirv/third_party/spirv-headers/LICENSE:SPIR-V headers (in dxil-spirv)" \
             "head:d3d12fe/dxil-spirv/third_party/bc-decoder/llvm_decoder.h:bc-decoder (in dxil-spirv)" \
             "head:d3d12fe/dxil-spirv/third_party/glslang-spirv/SpvBuilder.h:glslang SPIR-V builder (in dxil-spirv)"; do
        kind=${e%%:*}; rest=${e#*:}; path=${rest%%:*}; what=${rest#*:}
        [ -f "$F/$path" ] || { echo "第三者の表示の元が無い: $F/$path" >&2; exit 1; }
        printf '\n==== %s: src/gallium/frontends/%s ====\n\n' "$what" "$path"
        if [ "$kind" = file ]; then cat "$F/$path"; else head_comment "$F/$path"; fi
    done
} > "$D/THIRD-PARTY-NOTICES.txt"
{
    echo "$NAME"
    echo "元: $MESA_REPO の $MESA_COMMIT に、mesa-panfrost-kbase の patches/ を当てたもの ($SRC_REV)"
    echo "組み方: mesa-panfrost-kbase の build.sh (Android NDK $(sed -n 's/^Pkg.ReleaseName = //p' "$NDK/source.properties")、API $ANDROID_API、$("$LLVM/bin/llvm-config" --version) の LLVM で PC の道具)"
    echo "ライセンス: Mesa のライセンス (主に MIT) は LICENSE-mesa.rst、libd3d11_panfrost.so の中の第三者のコード (dxbc-spirv・dxil-spirv など、MIT・BSD-3-Clause) は THIRD-PARTY-NOTICES.txt"
    echo
    for f in libEGL_panfrost.so libgallium_panfrost.so libd3dadapter9_panfrost.so libd3d11_panfrost.so; do
        echo "$f: $(sha256sum "$D/$f" | cut -d' ' -f1)  NEEDED: $(readelf -d "$D/$f" | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | tr '\n' ' ')"
    done
} > "$D/BUILD-INFO.txt"
rm -f "$O/$NAME-arm64.zip"
# 時刻をそろえ、同じ中身なら同じ zip に近づける
find "$D" -exec touch -h -d '2000-01-01 00:00:00 UTC' {} +
(cd "$W" && zip -q -r -9 -X "$O/$NAME-arm64.zip" "$NAME")
(cd "$O" && sha256sum "$NAME-arm64.zip" > "$NAME-arm64.zip.sha256")
cat "$D/BUILD-INFO.txt"
cat "$O/$NAME-arm64.zip.sha256"
