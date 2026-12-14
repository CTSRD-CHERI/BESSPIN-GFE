"""Run benchmarks or diagnostics while vcu118-run.py owns the board."""

import os
from pathlib import Path
import subprocess
import sys
import time

MARKER = "FPGA_PROBE_REPLY"
SSH_TIMEOUT_SECONDS = 120


def ssh_probe(phase, ip):
    print(f"{phase} SSH probe at {time.time():.3f}", flush=True)
    key = Path(os.environ["FPGA_PROBE_KEY"])
    try:
        result = subprocess.run(
            ["ssh", "-i", str(key), "-o", "BatchMode=yes",
             "-o", "IdentitiesOnly=yes", "-o", f"ConnectTimeout={SSH_TIMEOUT_SECONDS}",
             "-o", "StrictHostKeyChecking=accept-new",
             "-o", f"UserKnownHostsFile={key.parent / 'known_hosts'}",
             f"root@{ip}", "echo FPGA_PROBE_SSH_OK"],
            timeout=SSH_TIMEOUT_SECONDS,
            check=False,
        )
        return result.returncode == 0
    except subprocess.TimeoutExpired:
        print(f"{phase} SSH probe timed out after {SSH_TIMEOUT_SECONDS} seconds", flush=True)
        return False


def serial_probe(console, phase):
    # Split the marker in the command to distinguish the response from terminal echo.
    console.sendline("printf 'FPGA_PROBE_%s\\n' REPLY")
    console.expect_exact_ignore_panic([MARKER], timeout=5)
    console.expect_exact_ignore_panic([r"[PEXPECT\PROMPT]>"], timeout=5)
    print(f"{phase}: serial responded at {time.time():.3f}", flush=True)


def detach(connection):
    import pexpect

    gdb = connection.gdb
    print(f"Interrupting GDB to issue detach at {time.time():.3f}", flush=True)
    gdb.sendintr()
    gdb.expect_exact("(gdb)", timeout=15)
    gdb.sendline("detach")
    # Require GDB's detach confirmation before accepting the next prompt.
    outcome = gdb.expect([r"\[Inferior .* detached\]", pexpect.TIMEOUT], timeout=15)
    if outcome != 0:
        raise RuntimeError("GDB did not confirm detach")
    gdb.expect_exact("(gdb)", timeout=5)
    print(f"GDB confirmed detach at {time.time():.3f}", flush=True)

    directory = Path(os.environ["FPGA_PROBE_DIR"])
    _, ip = (directory / "target").read_text().splitlines()
    try:
        serial_probe(connection.serial.cheribsd, "After detach, serial still open")
    except pexpect.TIMEOUT:
        print("After detach: serial probe timed out", flush=True)
    print(f"After detach: SSH responsive={ssh_probe('After detach', ip)}", flush=True)


def before(serial_console, device):
    console = serial_console.cheribsd
    serial_probe(console, "Before exit")
    console.sendline("ifconfig xae0 | awk '/inet / {print $2}'")
    console.expect([r"(?m)^([0-9]+(?:\.[0-9]+){3})[ \t]*\r?$"], timeout=5)
    ip = console.match.group(1)
    console.expect_prompt(timeout=5)
    directory = Path(os.environ["FPGA_PROBE_DIR"])
    (directory / "target").write_text(f"{device}\n{ip}\n")
    return ip


def run_probes(connection, device):
    ip = before(connection.serial, device)
    if os.environ.get("BOOT_ONLY") != "true":
        if not ssh_probe("Benchmark readiness", ip):
            raise RuntimeError("FPGA did not complete the SSH readiness check")
        print("Running benchmark uploads and tests with GDB attached", flush=True)
        subprocess.run(["bash", "jenkins/run-fpga-benchmarks.sh", ip], check=True)
        return

    if os.environ.get("KEEP_GDB_ATTACHED") != "true":
        print(f"Before exit: SSH responsive={ssh_probe('Before exit', ip)}", flush=True)
        detach(connection)
        return

    all_passed = True
    for attempt in range(1, 4):
        if attempt > 1:
            time.sleep(15)
        phase = f"GDB attached, attempt {attempt}/3"
        serial_probe(connection.serial.cheribsd, phase)
        passed = ssh_probe(phase, ip)
        print(f"{phase}: SSH responsive={passed}", flush=True)
        all_passed = all_passed and passed
    if not all_passed:
        raise RuntimeError("One or more SSH checks failed while GDB was attached")
    print("All three attached SSH checks passed", flush=True)


def after():
    from concurrent.futures import ThreadPoolExecutor
    import serial

    directory = Path(os.environ["FPGA_PROBE_DIR"])
    device, ip = (directory / "target").read_text().splitlines()
    print(f"Runner exited. Probing at {time.time():.3f}", flush=True)
    serial_ok = False
    with ThreadPoolExecutor(max_workers=1) as pool:
        ssh = pool.submit(ssh_probe, "After exit", ip)
        try:
            with serial.Serial(device, 115200, timeout=0.2) as port:
                port.write(b"\rprintf 'FPGA_PROBE_%s\\n' REPLY\r")
                response = bytearray()
                deadline = time.monotonic() + 6
                while time.monotonic() < deadline and MARKER.encode() not in response:
                    response.extend(port.read(256))
                serial_ok = MARKER.encode() in response
        except serial.SerialException as error:
            print(f"After exit: serial device error: {error}", flush=True)
        print(f"After exit: serial responsive={serial_ok} at {time.time():.3f}", flush=True)
        ssh_ok = ssh.result()
        print(f"After exit: SSH responsive={ssh_ok}", flush=True)
    return 0 if serial_ok and ssh_ok else 1


def instrument(path):
    source = path.read_text()
    anchor = "    # Finally interact with the console (if possible)"
    if source.count(anchor) != 1:
        raise RuntimeError("Could not locate the normal vcu118-run.py exit path")
    hook = (
        "    import runpy\n"
        '    probe = runpy.run_path(str(Path.cwd() / "jenkins/probe-fpga.py"))\n'
        "    probe['run_probes'](conn, tty_info.device)\n"
    )
    path.write_text(source.replace(anchor, hook + anchor))


if __name__ == "__main__":
    if sys.argv[1] == "--instrument":
        instrument(Path(sys.argv[2]))
    elif sys.argv[1] == "--after":
        sys.exit(after())
