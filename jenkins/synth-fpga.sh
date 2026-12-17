#!/usr/bin/env bash
set -eo pipefail

distro=$(lsb_release -cs)
tar -Jxf "bsc-install-$distro.tar.xz"
export BLUESPECDIR="$PWD/bsc-install/lib"
tar -xzf riscv-gnu-toolchain.tar.gz
mv local/scratch/jenkins/workspace/riscv-gnu-toolchain/label_exp/focal/riscv-gnu-sdk .
sdk="$PWD/riscv-gnu-sdk"
ln -sf riscv64-unknown-elf-gcc "$sdk/bin/riscv64-unknown-linux-gnu-gcc"
printf '%s\n' '#!/bin/sh' 'echo >&2 "OpenOCD is unavailable during synthesis"' 'exit 1' > "$sdk/bin/openocd"
chmod +x "$sdk/bin/openocd"
export PATH="$PWD/bsc-install/bin:$sdk/bin:$PATH"
export XILINXD_LICENSE_FILE=27020@lmserv-xilinx.cl.cam.ac.uk
source /local/ecad/xilinx/Vivado/2019.1/settings64.sh
set -u

case "$IMPLEMENTATION" in
    bluespec_cheri) processor=bluespec_p3_dual ;;
    bluespec_vanilla) processor=bluespec_p3 ;;
    *) exit 2 ;;
esac
core=bluespec-processors/P3/Toooba
branch=${TOOOBA_BRANCH%%@*}
git check-ref-format "refs/heads/$branch"
git submodule update --init --force -- "$core"
remote=origin
if [[ $TOOOBA_BRANCH == *@* ]]; then
    owner=${TOOOBA_BRANCH#*@}
    [[ $owner =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]]
    remote="https://github.com/$owner/Toooba.git"
fi
git -C "$core" fetch "$remote" "refs/heads/$branch"
git -C "$core" checkout --detach FETCH_HEAD
git -C "$core" log -1 --oneline
git -C "$core" submodule update --init --recursive
src="$core/src_SSITH_P3"
make -C "$src" full_clean
rm -f "$src"/xilinx_ip/hdl/mk*.v
make -C "$src" compile_synth -j2

memory=()
if [[ $branch == mem_versions ]]; then memory=(--mem-size=0xb9000000); fi
nice ./setup_soc_project.sh "${memory[@]}" "$processor"
GFE_REPORT_CONGESTION=1 nice ./build.sh "$processor"
nice ./get_ppa.sh "$processor" | tee ppa_overall.log
