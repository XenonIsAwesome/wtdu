#!/bin/sh
# Installs what building and testing wtdu-gui needs on Ubuntu (22.04 or later). For CI runners and
# containers: it changes the system. Runs as root, or with sudo.
set -eu

sudo=
if [ "$(id -u)" != 0 ]; then sudo=sudo; fi
export DEBIAN_FRONTEND=noninteractive
$sudo apt-get update -qq
$sudo apt-get install -y -qq --no-install-recommends ca-certificates curl git unzip wget gpg
# Ubuntu 22.04 has no clang 19; LLVM's own repository does.
if ! apt-cache policy clang-19 | grep -q 'Candidate: [0-9]'; then
    . /etc/os-release
    curl -fsSL https://apt.llvm.org/llvm-snapshot.gpg.key | $sudo gpg --dearmor --yes -o /usr/share/keyrings/llvm.gpg
    echo "deb [signed-by=/usr/share/keyrings/llvm.gpg] https://apt.llvm.org/$VERSION_CODENAME/ llvm-toolchain-$VERSION_CODENAME-19 main" |
        $sudo tee /etc/apt/sources.list.d/llvm.list >/dev/null
    $sudo apt-get update -qq
fi
$sudo apt-get install -y -qq --no-install-recommends clang-19 lld-19 libc6-dev libgcc-12-dev musl-dev \
    libwayland-dev libxcb1-dev libxcb-randr0-dev libxkbcommon-dev libfreetype-dev libharfbuzz-dev \
    libfontconfig-dev libdbus-1-dev libvulkan1 mesa-vulkan-drivers fonts-dejavu-core
