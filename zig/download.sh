#!/usr/bin/env sh
# Download a pinned Zig toolchain into ./zig/ so every contributor builds with
# the same compiler. Adapted from TigerBeetle's zig/download.sh.
set -eu

ZIG_MIRROR="https://ziglang.org/download"
ZIG_RELEASE="0.16.0"
ZIG_CHECKSUMS=$(cat<<EOF
${ZIG_MIRROR}/0.16.0/zig-aarch64-linux-0.16.0.tar.xz ea4b09bfb22ec6f6c6ceac57ab63efb6b46e17ab08d21f69f3a48b38e1534f17
${ZIG_MIRROR}/0.16.0/zig-aarch64-macos-0.16.0.tar.xz b23d70deaa879b5c2d486ed3316f7eaa53e84acf6fc9cc747de152450d401489
${ZIG_MIRROR}/0.16.0/zig-aarch64-windows-0.16.0.zip aee38316ee4111717900f45dd3130145c39289e105541d737eb8c5ed653c78ef
${ZIG_MIRROR}/0.16.0/zig-x86_64-linux-0.16.0.tar.xz 70e49664a74374b48b51e6f3fdfbf437f6395d42509050588bd49abe52ba3d00
${ZIG_MIRROR}/0.16.0/zig-x86_64-macos-0.16.0.tar.xz 0387557ed1877bc6a2e1802c8391953baddba76081876301c522f52977b52ba7
${ZIG_MIRROR}/0.16.0/zig-x86_64-windows-0.16.0.zip 68659eb5f1e4eb1437a722f1dd889c5a322c9954607f5edcf337bc3684a75a7e
EOF
)

if [ "$(uname -m)" = 'arm64' ] || [ "$(uname -m)" = 'aarch64' ]; then
    ZIG_ARCH="aarch64"
else
    ZIG_ARCH="x86_64"
fi

case "$(uname)" in
    Linux)
        ZIG_OS="linux"
        ZIG_EXTENSION=".tar.xz"
        ;;
    Darwin)
        ZIG_OS="macos"
        ZIG_EXTENSION=".tar.xz"
        ;;
    CYGWIN*|MINGW*|MSYS*)
        ZIG_OS="windows"
        ZIG_EXTENSION=".zip"
        ;;
    *)
        echo "Unknown OS: $(uname)"
        exit 1
        ;;
esac

ZIG_URL="${ZIG_MIRROR}/${ZIG_RELEASE}/zig-${ZIG_ARCH}-${ZIG_OS}-${ZIG_RELEASE}${ZIG_EXTENSION}"
ZIG_CHECKSUM_EXPECTED=$(echo "$ZIG_CHECKSUMS" | grep -F "$ZIG_URL" | cut -d ' ' -f 2)

if [ -z "$ZIG_CHECKSUM_EXPECTED" ]; then
    echo "No checksum recorded for $ZIG_URL"
    exit 1
fi

ZIG_ARCHIVE="./zig/cache/$(basename "$ZIG_URL")"
ZIG_DIRECTORY=$(basename "$ZIG_ARCHIVE" "$ZIG_EXTENSION")

checksum_valid() {
    [ -f "$ZIG_ARCHIVE" ] || return 1
    if command -v sha256sum > /dev/null; then
        ZIG_CHECKSUM_ACTUAL=$(sha256sum "$ZIG_ARCHIVE" | cut -d ' ' -f 1)
    elif command -v shasum > /dev/null; then
        ZIG_CHECKSUM_ACTUAL=$(shasum -a 256 "$ZIG_ARCHIVE" | cut -d ' ' -f 1)
    else
        echo "Neither sha256sum nor shasum available."
        exit 1
    fi
    [ "$ZIG_CHECKSUM_ACTUAL" = "$ZIG_CHECKSUM_EXPECTED" ]
}

if checksum_valid; then
    echo "Skip downloading Zig $ZIG_RELEASE."
else
    echo "Downloading Zig $ZIG_RELEASE ..."
    mkdir -p ./zig/cache
    if command -v curl > /dev/null; then
        curl --location --silent --show-error --output "$ZIG_ARCHIVE" "$ZIG_URL"
    elif command -v wget > /dev/null; then
        wget --quiet --output-document="$ZIG_ARCHIVE" "$ZIG_URL"
    else
        echo "Neither curl nor wget available."
        exit 1
    fi
    if ! checksum_valid; then
        echo "Checksum mismatch for $ZIG_ARCHIVE."
        exit 1
    fi
fi

echo "Extracting $ZIG_ARCHIVE ..."
case "$ZIG_EXTENSION" in
    ".tar.xz")
        tar -xf "$ZIG_ARCHIVE"
        ;;
    ".zip")
        unzip -q "$ZIG_ARCHIVE"
        ;;
    *)
        echo "Unexpected extension $ZIG_EXTENSION."
        exit 1
        ;;
esac

rm -rf zig/doc zig/lib
mv "$ZIG_DIRECTORY/LICENSE" zig/
mv "$ZIG_DIRECTORY/README.md" zig/
mv "$ZIG_DIRECTORY/doc" zig/
mv "$ZIG_DIRECTORY/lib" zig/
mv "$ZIG_DIRECTORY/zig" zig/
rmdir "$ZIG_DIRECTORY"

echo "Downloaded Zig $ZIG_RELEASE to $(pwd)/zig/zig"
