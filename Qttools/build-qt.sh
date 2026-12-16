#!/bin/sh
set -e

SRC_DIR=$(cd "$(dirname "$0")" && pwd)
EXTERNAL_LIBS_DIR=${EXTERNAL_LIBS_DIR:-$SRC_DIR/..}
STATIC_DIR=$(cd "$EXTERNAL_LIBS_DIR" && pwd)/static
WORK_DIR=$STATIC_DIR/build
QT_VERSION=6.12.1
QT_SOURCE_NAME=qtbase-everywhere-src-$QT_VERSION
QT_URL=https://download.qt.io/official_releases/qt/${QT_VERSION%.*}/$QT_VERSION/submodules/$QT_SOURCE_NAME.tar.xz
QTSVG_SOURCE_NAME=qtsvg-everywhere-src-$QT_VERSION
QTSVG_URL=https://download.qt.io/official_releases/qt/${QT_VERSION%.*}/$QT_VERSION/submodules/$QTSVG_SOURCE_NAME.tar.xz
QT_DIR=$STATIC_DIR/qt
QT_ARCHIVE_DIR=$STATIC_DIR/share/qt-src
CMAKE_URL=https://github.com/Kitware/CMake/releases/download/v3.31.12/cmake-3.31.12-linux-x86_64.tar.gz
XCB_URL=https://xcb.freedesktop.org/dist
XCB_PACKAGES="xcb-util-0.4.1 xcb-util-image-0.4.1 xcb-util-keysyms-0.4.1 xcb-util-renderutil-0.3.10 xcb-util-wm-0.4.2 xcb-util-cursor-0.1.6"
OPENSSL_VERSION=3.5.10
OPENSSL_SOURCE_NAME=openssl-$OPENSSL_VERSION
OPENSSL_URL=https://github.com/openssl/openssl/releases/download/$OPENSSL_SOURCE_NAME/$OPENSSL_SOURCE_NAME.tar.gz
OPENSSL_DIR=$STATIC_DIR/openssl
BROTLI_VERSION=1.2.1
BROTLI_SOURCE_NAME=brotli-$BROTLI_VERSION
BROTLI_URL=https://github.com/google/brotli/archive/refs/tags/v$BROTLI_VERSION.tar.gz
BROTLI_DIR=$STATIC_DIR/brotli
MESON_VERSION=1.11.2
MESON_SOURCE_NAME=meson-$MESON_VERSION
MESON_URL=https://github.com/mesonbuild/meson/releases/download/$MESON_VERSION/$MESON_SOURCE_NAME.tar.gz
XKBCOMMON_VERSION=1.13.3
XKBCOMMON_SOURCE_NAME=libxkbcommon-xkbcommon-$XKBCOMMON_VERSION
XKBCOMMON_URL=https://github.com/xkbcommon/libxkbcommon/archive/refs/tags/xkbcommon-$XKBCOMMON_VERSION.tar.gz
XKBCOMMON_DIR=$STATIC_DIR/xkbcommon
QT_EXCLUDE_LIBS=-Wl,--exclude-libs,libssl.a:libcrypto.a:libbrotlidec.a:libbrotlicommon.a:libxkbcommon.a:libxkbcommon-x11.a
CC=${CC:-gcc-14}
CXX=${CXX:-g++-14}
JOBS=$(nproc)
PKG_CONFIG_PATH="$BROTLI_DIR/lib/pkgconfig:$XKBCOMMON_DIR/lib/pkgconfig:$STATIC_DIR/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export PKG_CONFIG_PATH

for tool in tar make perl python3 ninja bison "$CC" "$CXX"; do
	if ! command -v "$tool" > /dev/null; then
		echo "$tool not found"
		exit 1
	fi
done

mkdir -p "$WORK_DIR" "$QT_ARCHIVE_DIR"

download()
{
	if command -v curl > /dev/null; then
		curl -L --fail -o "$2.part" "$1"
	elif command -v wget > /dev/null; then
		wget -O "$2.part" "$1"
	else
		echo "neither curl nor wget found"
		exit 1
	fi
	mv "$2.part" "$2"
}

unpack()
{
	if [ ! -f "$WORK_DIR/$2" ]; then
		download "$1" "$WORK_DIR/$2"
	fi
	if [ ! -d "$WORK_DIR/$3" ]; then
		tar -xf "$WORK_DIR/$2" -C "$WORK_DIR"
	fi
	if [ ! -d "$WORK_DIR/$3" ]; then
		echo "$WORK_DIR/$3 not found in $2"
		exit 1
	fi
}

CMAKE=cmake
CMAKE_VERSION=
if command -v cmake > /dev/null; then
	CMAKE_VERSION=$(cmake --version | sed -n 's/^cmake version \([0-9]*\.[0-9]*\).*/\1/p')
fi
CMAKE_MAJOR=${CMAKE_VERSION%%.*}
CMAKE_MINOR=${CMAKE_VERSION#*.}
if [ -z "$CMAKE_VERSION" ] || [ "$CMAKE_MAJOR" -lt 3 ] || { [ "$CMAKE_MAJOR" -eq 3 ] && [ "$CMAKE_MINOR" -lt 31 ]; }; then
	CMAKE_DIR=$WORK_DIR/$(basename "$CMAKE_URL" .tar.gz)
	if [ ! -x "$CMAKE_DIR/bin/cmake" ]; then
		CMAKE_ARCHIVE=$WORK_DIR/$(basename "$CMAKE_URL")
		if [ ! -f "$CMAKE_ARCHIVE" ]; then
			download "$CMAKE_URL" "$CMAKE_ARCHIVE"
		fi
		tar -xzf "$CMAKE_ARCHIVE" -C "$WORK_DIR"
	fi
	if [ ! -x "$CMAKE_DIR/bin/cmake" ]; then
		echo "$CMAKE_DIR/bin/cmake not found in $CMAKE_ARCHIVE"
		exit 1
	fi
	CMAKE=$CMAKE_DIR/bin/cmake
fi
CMAKE_BIN_DIR=$(dirname "$(command -v "$CMAKE")")
echo "using $("$CMAKE" --version | head -n 1) ($CMAKE)"

build_xcb()
{
	XCB_ARCHIVE=$WORK_DIR/$1.tar.xz
	if [ ! -f "$XCB_ARCHIVE" ]; then
		download "$XCB_URL/$1.tar.xz" "$XCB_ARCHIVE"
	fi
	if [ ! -d "$WORK_DIR/$1" ]; then
		tar -xJf "$XCB_ARCHIVE" -C "$WORK_DIR"
	fi
	(
		cd "$WORK_DIR/$1"
		./configure --prefix="$STATIC_DIR" --libdir="$STATIC_DIR/lib" --enable-static --disable-shared --with-pic CC="$CC"
		make -j"$JOBS"
		make install
	)
}

for package in $XCB_PACKAGES; do
	build_xcb "$package"
done

OPENSSL_ARCHIVE=$WORK_DIR/$OPENSSL_SOURCE_NAME.tar.gz
if [ ! -f "$OPENSSL_ARCHIVE" ]; then
	download "$OPENSSL_URL" "$OPENSSL_ARCHIVE"
fi
if [ ! -d "$WORK_DIR/$OPENSSL_SOURCE_NAME" ]; then
	tar -xzf "$OPENSSL_ARCHIVE" -C "$WORK_DIR"
fi
(
	cd "$WORK_DIR/$OPENSSL_SOURCE_NAME"
	./config --prefix="$OPENSSL_DIR" --libdir=lib no-shared no-tests -fPIC CC="$CC"
	make -j"$JOBS"
	make install_sw
)

unpack "$BROTLI_URL" "$BROTLI_SOURCE_NAME.tar.gz" "$BROTLI_SOURCE_NAME"
BROTLI_BUILD_DIR=$WORK_DIR/$BROTLI_SOURCE_NAME/build-static
rm -rf "$BROTLI_BUILD_DIR"
"$CMAKE" -S "$WORK_DIR/$BROTLI_SOURCE_NAME" -B "$BROTLI_BUILD_DIR" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_C_COMPILER="$CC" \
	-DCMAKE_INSTALL_PREFIX="$BROTLI_DIR" \
	-DCMAKE_INSTALL_LIBDIR=lib \
	-DBUILD_SHARED_LIBS=OFF \
	-DBROTLI_BUILD_TOOLS=OFF \
	-DBROTLI_DISABLE_TESTS=ON
"$CMAKE" --build "$BROTLI_BUILD_DIR" --parallel "$JOBS"
"$CMAKE" --install "$BROTLI_BUILD_DIR"

unpack "$MESON_URL" "$MESON_SOURCE_NAME.tar.gz" "$MESON_SOURCE_NAME"
MESON_SCRIPT=$WORK_DIR/$MESON_SOURCE_NAME/meson.py
unpack "$XKBCOMMON_URL" "$XKBCOMMON_SOURCE_NAME.tar.gz" "$XKBCOMMON_SOURCE_NAME"
XKBCOMMON_BUILD_DIR=$WORK_DIR/$XKBCOMMON_SOURCE_NAME/build-static
rm -rf "$XKBCOMMON_BUILD_DIR"
CC="$CC" python3 "$MESON_SCRIPT" setup "$XKBCOMMON_BUILD_DIR" "$WORK_DIR/$XKBCOMMON_SOURCE_NAME" \
	--prefix="$XKBCOMMON_DIR" \
	--libdir=lib \
	--buildtype=release \
	-Ddefault_library=static \
	-Db_staticpic=true \
	-Denable-x11=true \
	-Denable-wayland=false \
	-Denable-tools=false \
	-Denable-docs=false \
	-Denable-xkbregistry=false \
	-Denable-bash-completion=false \
	-Dxkb-config-root=/usr/share/X11/xkb \
	-Dxkb-config-extra-path=/etc/xkb \
	-Dx-locale-root=/usr/share/X11/locale
python3 "$MESON_SCRIPT" compile -C "$XKBCOMMON_BUILD_DIR" -j "$JOBS"
python3 "$MESON_SCRIPT" install -C "$XKBCOMMON_BUILD_DIR"

QT_ARCHIVE=$QT_ARCHIVE_DIR/$QT_SOURCE_NAME.tar.xz
if [ ! -f "$QT_ARCHIVE" ]; then
	download "$QT_URL" "$QT_ARCHIVE"
fi
QT_SOURCE_DIR=$WORK_DIR/$QT_SOURCE_NAME
if [ ! -d "$QT_SOURCE_DIR" ]; then
	tar -xJf "$QT_ARCHIVE" -C "$WORK_DIR"
fi
if [ ! -x "$QT_SOURCE_DIR/configure" ]; then
	echo "$QT_SOURCE_DIR/configure not found in $QT_ARCHIVE"
	exit 1
fi
QT_BUILD_DIR=$QT_SOURCE_DIR/build-shared
rm -rf "$QT_BUILD_DIR"
mkdir -p "$QT_BUILD_DIR"
(
	cd "$QT_BUILD_DIR"
	PATH=$CMAKE_BIN_DIR:$PATH "$QT_SOURCE_DIR/configure" \
		-prefix "$QT_DIR" \
		-shared \
		-no-rpath \
		-release \
		-nomake examples \
		-nomake tests \
		-qt-zlib \
		-qt-libpng \
		-qt-libjpeg \
		-qt-pcre \
		-qt-harfbuzz \
		-qt-doubleconversion \
		-qt-freetype \
		-fontconfig \
		-no-icu \
		-no-glib \
		-no-dbus \
		-openssl-linked \
		-no-gtk \
		-no-libudev \
		-no-evdev \
		-no-libinput \
		-no-mtdev \
		-no-tslib \
		-no-eglfs \
		-no-feature-zstd \
		-no-feature-system-libb2 \
		-no-feature-liburing \
		-no-feature-system-textmarkdownreader \
		-xcb \
		-xcb-xlib \
		-feature-xcb-glx \
		-feature-wayland \
		-feature-wayland-client \
		-feature-waylandscanner \
		-feature-wayland-egl \
		-qpa "xcb;wayland" \
		-opengl desktop \
		-- \
		-DCMAKE_C_COMPILER="$CC" \
		-DCMAKE_CXX_COMPILER="$CXX" \
		-DOPENSSL_ROOT_DIR="$OPENSSL_DIR" \
		-DOPENSSL_USE_STATIC_LIBS=ON \
		-DCMAKE_SHARED_LINKER_FLAGS="$QT_EXCLUDE_LIBS" \
		-DCMAKE_MODULE_LINKER_FLAGS="$QT_EXCLUDE_LIBS"
)
"$CMAKE" --build "$QT_BUILD_DIR" --parallel "$JOBS"
"$CMAKE" --install "$QT_BUILD_DIR"

QTSVG_ARCHIVE=$QT_ARCHIVE_DIR/$QTSVG_SOURCE_NAME.tar.xz
if [ ! -f "$QTSVG_ARCHIVE" ]; then
	download "$QTSVG_URL" "$QTSVG_ARCHIVE"
fi
QTSVG_SOURCE_DIR=$WORK_DIR/$QTSVG_SOURCE_NAME
if [ ! -d "$QTSVG_SOURCE_DIR" ]; then
	tar -xJf "$QTSVG_ARCHIVE" -C "$WORK_DIR"
fi
QTSVG_BUILD_DIR=$QTSVG_SOURCE_DIR/build-shared
rm -rf "$QTSVG_BUILD_DIR"
mkdir -p "$QTSVG_BUILD_DIR"
(
	cd "$QTSVG_BUILD_DIR"
	PATH=$CMAKE_BIN_DIR:$PATH
	LD_LIBRARY_PATH=$QT_DIR/lib
	export PATH LD_LIBRARY_PATH
	"$QT_DIR/bin/qt-configure-module" "$QTSVG_SOURCE_DIR" -- -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX"
	"$CMAKE" --build . --parallel "$JOBS"
	"$CMAKE" --install .
)

LICENSE_DIR=$QT_DIR/licenses
FREETYPE_DIR=$QT_SOURCE_DIR/src/3rdparty/freetype
FREETYPE_YEAR=$(sed -n 's/^ \* Copyright (C) [0-9]*-\([0-9]*\) by$/\1/p' "$FREETYPE_DIR/include/freetype/freetype.h" | head -n 1)
mkdir -p "$LICENSE_DIR"
{
	printf 'Portions of this software are copyright (C) %s The FreeType Project\n(https://freetype.org).  All rights reserved.\n' "$FREETYPE_YEAR"
	for file in LICENSE.txt docs/FTL.TXT BDF-LICENSE.txt PCF-LICENSE.txt ZLIB-LICENSE.txt; do
		printf '\n\n'
		cat "$FREETYPE_DIR/$file"
	done
} > "$LICENSE_DIR/FreeType.txt"
cp -f "$WORK_DIR/$XKBCOMMON_SOURCE_NAME/LICENSE" "$LICENSE_DIR/libxkbcommon.txt"
for package in $XCB_PACKAGES; do
	printf '%s\n\n' "$package"
	cat "$WORK_DIR/$package/COPYING"
	printf '\n\n'
done > "$LICENSE_DIR/xcb-util.txt"
cp -f "$WORK_DIR/$BROTLI_SOURCE_NAME/LICENSE" "$LICENSE_DIR/Brotli.txt"
cp -f "$WORK_DIR/$OPENSSL_SOURCE_NAME/LICENSE.txt" "$LICENSE_DIR/OpenSSL.txt"

echo "Qt $QT_VERSION (qtbase, qtsvg) installed in $QT_DIR, license texts of the libraries linked into it in $LICENSE_DIR, Qt sources in $QT_ARCHIVE_DIR"
