#!/usr/bin/env bash
set -euo pipefail
ip=${1:?Expected FPGA IP address}
regex=$SpecBenchmark
if [[ $regex == All ]]; then regex='.*'; fi

remote="root@$ip"
opts=(-i "$FPGA_PROBE_KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=120
      -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$FPGA_PROBE_DIR/known_hosts")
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
