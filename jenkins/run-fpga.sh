#!/usr/bin/env bash
set -eu
: "${BranchToBuild:?}" "${Implementation:?}" "${Px:?}" "${SpecBenchmark:?}"
[[ $Px == P3 && -s design_1.bit && -s design_1.ltx ]] || {
    echo "Expected a P3 bitstream and matching probes" >&2
    exit 1
}
export WORKSPACE="$PWD"
{
    echo "$BranchToBuild $Implementation $Px $SpecBenchmark"
    for repo in . cheribuild cheri-evaluation; do
        echo "$repo $(git -C "$repo" rev-parse HEAD)"
    done
    echo "CheriBSD ${CHERIBSD_BRANCH:-dev} ${CHERIBSD_BUILD:-latest successful}"
    echo "Synthesis ${SYNTH_BUILD:-latest successful}"
    sha256sum design_1.bit design_1.ltx kernel-*.xz
} > experiment.txt

mkdir -p riscv-gnu-toolchain tools
source /local/ecad/xilinx/Vivado/2019.1/settings64.sh
set -o pipefail
tar -C tools -xf gdb-native-linux.tar.xz
tar -C tools -xf riscv-openocd-native-linux-noble.tar.xz
export PATH="$PWD/tools/bin:$PATH"
if ! python3 -c 'import serial'; then
    python3 -m venv python-venv
    source python-venv/bin/activate
    python3 -m pip install pyserial
fi

bios=bbl-gfe-riscv64
kernel=kernel-riscv64.GFE-NODEBUG
if [[ $Implementation == bluespec_cheri ]]; then
    bios+=-purecap
    kernel=kernel-riscv64-purecap.CHERI-GFE-NODEBUG
fi
unxz "$kernel.xz"

TRAIN=1
BENCHES=all
case "$BranchToBuild" in
    super_eval) TRAIN='' ;;
    cheri-cloadtags-wedge-debug) TRAIN=true; BENCHES=all_cheri ;;
    ldh35*) TRAIN=''; BENCHES=none ;;
esac
regex=$SpecBenchmark
if [[ $regex == All ]]; then regex='.*'; fi

prepare_suite() {
    local abi=$1 suffix=$2 dir="spec2006_$1"
    mkdir "$dir" "benches/$abi"
    tar -C "$dir" -xf spec2006*"$suffix".tar.xz
    cp cheri-evaluation/202203-riscv-spec2006/* "$dir/"
    (cd "$dir" && sh preparespecint.sh)
    tar -C "benches/$abi" -xf benches/*"$suffix".tar.xz
}
if [[ ${BOOT_ONLY:-false} != true ]]; then
    if [[ $BENCHES == all ]]; then prepare_suite riscv riscv64; fi
    if [[ $Implementation == bluespec_cheri ]]; then prepare_suite cheri purecap; fi
fi

# Install a temporary key in the newly booted test image.
keydir=$(mktemp -d)
trap 'rm -rf "$keydir"' EXIT
ssh-keygen -q -t ed25519 -C fpga -f "$keydir/key" -N ''
args=(--test-command="dhclient xae0" --test-command="mkdir -p /root/.ssh")
pub=$(cat "$keydir/key.pub")
redirect='>'
while [[ -n $pub ]]; do
    args+=(--test-command="printf '%s' '${pub:0:80}' $redirect /root/.ssh/authorized_keys")
    pub=${pub:80}
    redirect='>>'
done
args+=(--test-command="echo >> /root/.ssh/authorized_keys"
       --test-command="sysctl security.cheri.runtime_revocation_async=1"
       --test-command="sysctl security.cheri.runtime_revocation_default=1")
if [[ ${BOOT_ONLY:-false} == true ]]; then
    export FPGA_PROBE_KEY="$keydir/key" FPGA_PROBE_DIR="$keydir"
    python3 jenkins/probe-fpga.py --instrument cheribuild/vcu118-run.py
fi
cheribuild/vcu118-run.py --bitfile design_1.bit --ltxfile design_1.ltx \
    --bios "$bios" --kernel "$kernel" --num-cores 2 --benchmark-config \
    "${args[@]}" 2>&1 | tee bsd_boot_log.txt
if [[ ${BOOT_ONLY:-false} == true ]]; then
    if [[ ${KEEP_GDB_ATTACHED:-false} != true ]]; then
        python3 jenkins/probe-fpga.py --after 2>&1 | tee -a bsd_boot_log.txt
    fi
    exit 0
fi
sleep 60
ip=$(grep -oP 'bound to \K[0-9]+(\.[0-9]+){3}' bsd_boot_log.txt | tail -1)
[[ -n $ip ]]
remote="root@$ip"
opts=(-i "$keydir/key" -o IdentitiesOnly=yes -o BatchMode=yes
      -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$keydir/known_hosts")
run_suite() {
    local dir=${1##*/} command=$2
    scp "${opts[@]}" -r "$1" "$remote:/tmp/"
    ssh "${opts[@]}" "$remote" "cd /tmp/$dir && $command"
    mkdir -p "results/$dir"
    scp "${opts[@]}" "$remote:/tmp/$dir/*.csv" "results/$dir/"
    ssh "${opts[@]}" "$remote" "rm -rf /tmp/$dir"
}
spec="export TRAIN='$TRAIN' REF='' && sh runspecinttest.sh"
if [[ $BENCHES == all ]]; then
    run_suite spec2006_riscv "$spec riscv64 0 '$regex'"
fi
if [[ $Implementation == bluespec_cheri ]]; then
    run_suite spec2006_cheri "export _RUNTIME_QUARANTINE_DENOMINATOR=4 && $spec cheri128 0 '$regex'"
fi
if [[ $BENCHES == all ]]; then
    run_suite benches/riscv './run_all.sh native'
fi
if [[ $BENCHES != none && $Implementation == bluespec_cheri ]]; then
    run_suite benches/cheri './run_all.sh native'
fi
