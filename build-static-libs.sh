#!/bin/sh
set -e

SRC_DIR=$(cd "$(dirname "$0")" && pwd)
EXTERNAL_LIBS_DIR=${EXTERNAL_LIBS_DIR:-$SRC_DIR}
STATIC_DIR=$(cd "$EXTERNAL_LIBS_DIR" && pwd)/static
WORK_DIR=$STATIC_DIR/build
CMAKE_URL=https://github.com/Kitware/CMake/releases/download/v3.31.12/cmake-3.31.12-linux-x86_64.tar.gz
OS=$(uname -s)
PLATFORM_CMAKE_ARGS=
FLUIDSYNTH_PLATFORM_ARGS=
if [ "$OS" = Darwin ]; then
	# macOS: Apple silicon, built for the oldest macOS the package supports. Homebrew stays out of it - its
	# libraries are built for the macOS they were installed on, and a static library must not pull one in.
	CC=${CC:-clang}
	CXX=${CXX:-clang++}
	JOBS=$(sysctl -n hw.ncpu)
	MACOSX_DEPLOYMENT_TARGET=${MACOSX_DEPLOYMENT_TARGET:-14.0}
	export MACOSX_DEPLOYMENT_TARGET
	PLATFORM_CMAKE_ARGS="-DCMAKE_OSX_DEPLOYMENT_TARGET=$MACOSX_DEPLOYMENT_TARGET -DCMAKE_OSX_ARCHITECTURES=arm64"
	PLATFORM_CMAKE_ARGS="$PLATFORM_CMAKE_ARGS -DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local -DCMAKE_SYSTEM_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local"
	PKG_CONFIG_LIBDIR="$STATIC_DIR/lib/pkgconfig"
	export PKG_CONFIG_LIBDIR
	# fluidsynth builds a FluidSynth.framework on macOS instead of libfluidsynth.a
	FLUIDSYNTH_PLATFORM_ARGS="-Denable-framework=OFF -Denable-coreaudio=OFF -Denable-coremidi=OFF"
else
	CC=${CC:-gcc-14}
	CXX=${CXX:-g++-14}
	JOBS=$(nproc)
fi
PKG_CONFIG_PATH="$STATIC_DIR/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export PKG_CONFIG_PATH

for tool in git "$CC" "$CXX"; do
	if ! command -v "$tool" > /dev/null; then
		echo "$tool not found"
		exit 1
	fi
done

mkdir -p "$WORK_DIR"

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
echo "using $("$CMAKE" --version | head -n 1) ($CMAKE)"

fetch()
{
	if [ ! -d "$WORK_DIR/$1-$3" ]; then
		git clone --depth 1 --branch "$3" "$2" "$WORK_DIR/$1-$3"
	fi
	SOURCE_DIR=$WORK_DIR/$1-$3
}

build()
{
	"$CMAKE" -S "$SOURCE_DIR" -B "$SOURCE_DIR/build-static" \
		-DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_INSTALL_PREFIX="$STATIC_DIR" \
		-DCMAKE_PREFIX_PATH="$STATIC_DIR" \
		-DCMAKE_INSTALL_LIBDIR=lib \
		-DCMAKE_C_COMPILER="$CC" \
		-DCMAKE_CXX_COMPILER="$CXX" \
		-DCMAKE_POSITION_INDEPENDENT_CODE=ON \
		-DBUILD_SHARED_LIBS=OFF \
		$PLATFORM_CMAKE_ARGS \
		"$@"
	"$CMAKE" --build "$SOURCE_DIR/build-static" --parallel "$JOBS"
	"$CMAKE" --install "$SOURCE_DIR/build-static"
}

fetch SDL https://github.com/libsdl-org/SDL.git release-3.4.18
build \
	-DSDL_SHARED=OFF \
	-DSDL_STATIC=ON \
	-DSDL_TEST_LIBRARY=OFF \
	-DSDL_TESTS=OFF \
	-DSDL_EXAMPLES=OFF

fetch SDL_image https://github.com/libsdl-org/SDL_image.git release-3.4.8
build \
	-DSDLIMAGE_VENDORED=OFF \
	-DSDLIMAGE_BACKEND_STB=ON \
	-DSDLIMAGE_PNG_LIBPNG=OFF \
	-DSDLIMAGE_AVIF=OFF \
	-DSDLIMAGE_JXL=OFF \
	-DSDLIMAGE_TIF=OFF \
	-DSDLIMAGE_WEBP=OFF \
	-DSDLIMAGE_SAMPLES=OFF \
	-DSDLIMAGE_TESTS=OFF

fetch fluidsynth https://github.com/FluidSynth/fluidsynth.git v2.6.1
git -C "$SOURCE_DIR" submodule update --init --recursive
build \
	-Dosal=cpp11 \
	-Denable-alsa=OFF \
	-Denable-aufile=OFF \
	-Denable-dbus=OFF \
	-Denable-ipv6=OFF \
	-Denable-jack=OFF \
	-Denable-ladspa=OFF \
	-Denable-libsndfile=OFF \
	-Denable-midishare=OFF \
	-Denable-network=OFF \
	-Denable-openmp=OFF \
	-Denable-oss=OFF \
	-Denable-pipewire=OFF \
	-Denable-pulseaudio=OFF \
	-Denable-readline=OFF \
	-Denable-sdl3=OFF \
	-Denable-systemd=OFF \
	$FLUIDSYNTH_PLATFORM_ARGS

fetch SDL_mixer https://github.com/libsdl-org/SDL_mixer.git release-3.2.4
MIXER_PATCH=$SRC_DIR/patches/SDL_mixer-fluidsynth-shared-synth.patch
if ! git -C "$SOURCE_DIR" apply --reverse --check "$MIXER_PATCH" > /dev/null 2>&1; then
	git -C "$SOURCE_DIR" apply "$MIXER_PATCH"
fi
build \
	-DSDLMIXER_VENDORED=OFF \
	-DSDLMIXER_EXAMPLES=OFF \
	-DSDLMIXER_TESTS=OFF \
	-DSDLMIXER_FLAC=ON \
	-DSDLMIXER_FLAC_DRFLAC=ON \
	-DSDLMIXER_FLAC_LIBFLAC=OFF \
	-DSDLMIXER_GME=OFF \
	-DSDLMIXER_MOD=OFF \
	-DSDLMIXER_MP3=ON \
	-DSDLMIXER_MP3_DRMP3=ON \
	-DSDLMIXER_MP3_MPG123=OFF \
	-DSDLMIXER_MIDI=ON \
	-DSDLMIXER_MIDI_FLUIDSYNTH=ON \
	-DSDLMIXER_MIDI_FLUIDSYNTH_SHARED=OFF \
	-DSDLMIXER_MIDI_TIMIDITY=ON \
	-DSDLMIXER_OPUS=OFF \
	-DSDLMIXER_VORBIS_STB=ON \
	-DSDLMIXER_VORBIS_TREMOR=OFF \
	-DSDLMIXER_VORBIS_VORBISFILE=OFF \
	-DSDLMIXER_WAVE=ON \
	-DSDLMIXER_WAVPACK=OFF

fetch SDL_net https://github.com/libsdl-org/SDL_net.git release-3.2.0
build \
	-DSDLNET_SAMPLES=OFF

fetch SDL_ttf https://github.com/libsdl-org/SDL_ttf.git release-3.2.2
git -C "$SOURCE_DIR" submodule update --init external/freetype
build \
	-DSDLTTF_VENDORED=ON \
	-DSDLTTF_HARFBUZZ=OFF \
	-DSDLTTF_PLUTOSVG=OFF \
	-DSDLTTF_SAMPLES=OFF

fetch OpenXR-SDK https://github.com/KhronosGroup/OpenXR-SDK.git release-1.1.65
build \
	-DDYNAMIC_LOADER=OFF \
	-DBUILD_WITH_SYSTEM_JSONCPP=OFF \
	-DBUILD_API_LAYERS=OFF \
	-DBUILD_TESTS=OFF

if [ "$OS" = Darwin ]; then
	# macOS has no Vulkan loader of its own: the package brings one, built for the same macOS, as a shared
	# library (the loader is not meant to be linked statically) that finds MoltenVK through VK_DRIVER_FILES.
	fetch Vulkan-Headers https://github.com/KhronosGroup/Vulkan-Headers.git v1.4.363
	build
	fetch Vulkan-Loader https://github.com/KhronosGroup/Vulkan-Loader.git v1.4.363
	build \
		-DBUILD_SHARED_LIBS=ON \
		-DCMAKE_INSTALL_NAME_DIR=@rpath \
		-DBUILD_TESTS=OFF \
		-DVULKAN_HEADERS_INSTALL_DIR="$STATIC_DIR"
fi

echo "SDL3, SDL3_image, SDL3_mixer, SDL3_net, SDL3_ttf, FluidSynth and the OpenXR loader$([ "$OS" = Darwin ] && echo ' and the Vulkan loader') installed in $STATIC_DIR"
