#!/bin/sh
set -e

SRC_DIR=$(cd "$(dirname "$0")" && pwd)
EXTERNAL_LIBS_DIR=${EXTERNAL_LIBS_DIR:-$SRC_DIR/..}
mkdir -p "$EXTERNAL_LIBS_DIR"
EXTERNAL_LIBS_DIR=$(cd "$EXTERNAL_LIBS_DIR" && pwd)
WORK_DIR=$EXTERNAL_LIBS_DIR/build
STATIC_DIR=$EXTERNAL_LIBS_DIR/static
QT_VERSION=6.12.1
QT_DIR=$STATIC_DIR/qt
QTBASE_NAME=qtbase-everywhere-src-$QT_VERSION
QTSVG_NAME=qtsvg-everywhere-src-$QT_VERSION
QT_URL=https://download.qt.io/official_releases/qt/${QT_VERSION%.*}/$QT_VERSION/submodules
JOBS=$(sysctl -n hw.ncpu)

# clang, ld, cmake and the configure scripts take the minimum macOS from the environment
MACOSX_DEPLOYMENT_TARGET=${MACOSX_DEPLOYMENT_TARGET:-14.0}
export MACOSX_DEPLOYMENT_TARGET
CMAKE_MACOS="-DCMAKE_OSX_DEPLOYMENT_TARGET=$MACOSX_DEPLOYMENT_TARGET -DCMAKE_OSX_ARCHITECTURES=arm64"

if [ "$(uname -s)" != "Darwin" ]; then
	echo "build-qt-macos.sh is for macOS, use build-qt.sh on Linux"
	exit 1
fi
if ! command -v brew > /dev/null; then
	echo "Homebrew not found, install it from https://brew.sh"
	exit 1
fi
if ! xcrun --sdk macosx --show-sdk-path > /dev/null 2>&1; then
	echo "no macOS SDK found, install Xcode or the Command Line Tools (xcode-select --install)"
	exit 1
fi

missing=
for formula in pkgconf cmake ninja; do
	if ! brew list --versions "$formula" > /dev/null; then
		missing="$missing $formula"
	fi
done
if [ -n "$missing" ]; then
	# shellcheck disable=SC2086
	brew install $missing
fi

mkdir -p "$WORK_DIR"

download()
{
	curl -L --fail -o "$2.part" "$1"
	mv "$2.part" "$2"
}

# unpack URL ARCHIVE FOLDER: downloads ARCHIVE into WORK_DIR if needed and unpacks it there, FOLDER is its top folder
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

# -------------------------------------------------------------------------------------------------
# Qt: frameworks with Qt's own zlib, libpng, libjpeg, PCRE2 and HarfBuzz; TLS through Secure Transport, so neither
# OpenSSL nor ICU, GLib or D-Bus come along

if [ ! -d "$QT_DIR/lib/QtCore.framework" ]; then
	unpack "$QT_URL/$QTBASE_NAME.tar.xz" "$QTBASE_NAME.tar.xz" "$QTBASE_NAME"
	# Qt 6.12 supports macOS 14.4 and newer, only because of os_sync_wait_on_address (); the patch lets it fall back
	# to the kernel's ulock calls below 14.4
	if ! grep -q __ulock_wait2 "$WORK_DIR/$QTBASE_NAME/src/corelib/thread/qfutex_mac_p.h"; then
		patch -d "$WORK_DIR/$QTBASE_NAME" -p1 < "$SRC_DIR/qtbase-macos14.patch"
	fi
	rm -rf "$WORK_DIR/$QTBASE_NAME/build-macos"
	mkdir -p "$WORK_DIR/$QTBASE_NAME/build-macos"
	(
		cd "$WORK_DIR/$QTBASE_NAME/build-macos"
		# shellcheck disable=SC2086
		../configure \
			-prefix "$QT_DIR" \
			-release \
			-nomake examples \
			-nomake tests \
			-qt-zlib \
			-qt-libpng \
			-qt-libjpeg \
			-qt-pcre \
			-qt-harfbuzz \
			-qt-doubleconversion \
			-no-icu \
			-no-glib \
			-no-dbus \
			-no-openssl \
			-no-feature-zstd \
			-no-feature-system-libb2 \
			-no-feature-sql \
			-no-feature-vulkan \
			-- \
			$CMAKE_MACOS
		cmake --build . --parallel "$JOBS"
		cmake --install .
	)
fi

if [ ! -d "$QT_DIR/lib/QtSvg.framework" ]; then
	unpack "$QT_URL/$QTSVG_NAME.tar.xz" "$QTSVG_NAME.tar.xz" "$QTSVG_NAME"
	rm -rf "$WORK_DIR/$QTSVG_NAME/build-macos"
	mkdir -p "$WORK_DIR/$QTSVG_NAME/build-macos"
	(
		cd "$WORK_DIR/$QTSVG_NAME/build-macos"
		# shellcheck disable=SC2086
		"$QT_DIR/bin/qt-configure-module" .. -- $CMAKE_MACOS
		cmake --build . --parallel "$JOBS"
		cmake --install .
	)
fi

echo "Qt $QT_VERSION (qtbase, qtsvg) for macOS $MACOSX_DEPLOYMENT_TARGET installed in $QT_DIR"
