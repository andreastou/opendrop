#!/bin/bash
# Build OpenDrop-x86_64.AppImage. Meant for Ubuntu 22.04 (GitHub Actions);
# the result runs on newer distros such as Bazzite/Fedora.
#
# Needs: build-essential cmake git curl patchelf file python3-venv librsvg2-bin
#        libpcap-dev libev-dev libnl-3-dev libnl-genl-3-dev libnl-route-3-dev libarchive13
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="$REPO/packaging/appimage"
WORK="${WORK:-$REPO/build/appimage}"
APPDIR="$WORK/AppDir"
PYTHON_VERSION="${PYTHON_VERSION:-3.12}"
OWL_REPO="https://github.com/seemoo-lab/owl.git"
OWL_COMMIT="${OWL_COMMIT:-0ee3263f944ea721c355f826aa90d636d012a512}"
APPIMAGETOOL_URL="https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"

rm -rf "$APPDIR"
mkdir -p "$WORK" "$APPDIR/usr/lib/owl/lib"

# Copy the shared libraries a binary needs, leaving out ones every distro has.
bundle_libs() {
    local bin="$1" dest="$2"
    ldd "$bin" | awk '/=> \//{print $3}' | while read -r lib; do
        case "$(basename "$lib")" in
            libc.so* | libm.so* | libdl.so* | librt.so* | libpthread.so* | ld-linux* | \
                libsystemd.so* | libdbus-1.so* | libgcc_s.so* | libstdc++.so*) continue ;;
        esac
        cp -nL "$lib" "$dest/"
    done
}

echo "== Building OWL ($OWL_COMMIT)"
if [[ ! -d "$WORK/owl/.git" ]]; then
    git clone --recursive "$OWL_REPO" "$WORK/owl"
fi
git -C "$WORK/owl" fetch --depth 1 origin "$OWL_COMMIT" 2>/dev/null || true
git -C "$WORK/owl" checkout -q "$OWL_COMMIT"
git -C "$WORK/owl" submodule update --init --recursive
cmake -S "$WORK/owl" -B "$WORK/owl/build" -DCMAKE_BUILD_TYPE=Release -Wno-dev >/dev/null
cmake --build "$WORK/owl/build" --target owl -j"$(nproc)"
cp "$WORK/owl/build/daemon/owl" "$APPDIR/usr/lib/owl/owl"
bundle_libs "$APPDIR/usr/lib/owl/owl" "$APPDIR/usr/lib/owl/lib"
cp "$SRC/owl-root.sh" "$APPDIR/usr/lib/owl/owl-root.sh"
cp "$WORK/owl/COPYING" "$APPDIR/usr/lib/owl/COPYING"

echo "== Installing Python $PYTHON_VERSION"
python3 -m venv "$WORK/pbs-venv"
"$WORK/pbs-venv/bin/pip" install -q "pbs-installer[download,install]"
"$WORK/pbs-venv/bin/python" -m pbs_installer "$PYTHON_VERSION" -d "$APPDIR/usr/python"
PY="$APPDIR/usr/python/bin/python3"

echo "== Installing OpenDrop"
"$PY" -m pip install -q --no-cache-dir --upgrade pip
"$PY" -m pip install -q --no-cache-dir "$REPO"
find "$APPDIR/usr/python" -name '__pycache__' -prune -exec rm -rf {} +
rm -rf "$APPDIR/usr/python/lib/python$PYTHON_VERSION/test" \
    "$APPDIR/usr/python/lib/python$PYTHON_VERSION/idlelib" \
    "$APPDIR/usr/python/lib/python$PYTHON_VERSION/tkinter" \
    "$APPDIR/usr/python/include"

echo "== Bundling libarchive"
LIBARCHIVE_SO="$(ldconfig -p | awk '/libarchive\.so\.13 .*x86-64/{print $NF; exit}')"
if [[ -z "$LIBARCHIVE_SO" ]]; then
    echo "libarchive.so.13 not found; install libarchive13" >&2
    exit 1
fi
cp -L "$LIBARCHIVE_SO" "$APPDIR/usr/lib/libarchive.so.13"
bundle_libs "$LIBARCHIVE_SO" "$APPDIR/usr/lib"
# RUNPATH is not inherited by dependencies, so every bundled library needs it
for so in "$APPDIR"/usr/lib/*.so*; do
    patchelf --set-rpath '$ORIGIN' "$so"
done

echo "== Desktop integration"
cp "$SRC/AppRun" "$APPDIR/AppRun"
cp "$SRC/opendrop.desktop" "$APPDIR/opendrop.desktop"
mkdir -p "$APPDIR/usr/share/icons/hicolor/scalable/apps" "$APPDIR/usr/share/icons/hicolor/256x256/apps"
cp "$SRC/opendrop.svg" "$APPDIR/usr/share/icons/hicolor/scalable/apps/opendrop.svg"
rsvg-convert -w 256 -h 256 "$SRC/opendrop.svg" -o "$APPDIR/usr/share/icons/hicolor/256x256/apps/opendrop.png"
cp "$APPDIR/usr/share/icons/hicolor/256x256/apps/opendrop.png" "$APPDIR/opendrop.png"
chmod +x "$APPDIR/AppRun" "$APPDIR/usr/lib/owl/owl" "$APPDIR/usr/lib/owl/owl-root.sh"

echo "== Smoke test"
LIBARCHIVE="$APPDIR/usr/lib/libarchive.so.13" "$PY" -c \
    "import libarchive, zeroconf, PIL, opendrop.cli; print('imports ok')"
LD_LIBRARY_PATH="$APPDIR/usr/lib/owl/lib" "$APPDIR/usr/lib/owl/owl" -i none 2>&1 | head -n 3 || true

echo "== Packing AppImage"
if [[ ! -x "$WORK/appimagetool" ]]; then
    curl -fsSL -o "$WORK/appimagetool" "$APPIMAGETOOL_URL"
    chmod +x "$WORK/appimagetool"
fi
mkdir -p "$REPO/dist"
ARCH=x86_64 "$WORK/appimagetool" --appimage-extract-and-run --no-appstream \
    "$APPDIR" "$REPO/dist/OpenDrop-x86_64.AppImage"
echo "Built $REPO/dist/OpenDrop-x86_64.AppImage"
