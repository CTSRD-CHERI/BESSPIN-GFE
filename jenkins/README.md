# Cambridge FPGA experiments

The manual Pipeline job `cheribsd-gfe-run-fpga-experimental-pipeline` reads
`jenkins/Jenkinsfile.run-fpga` from BESSPIN-GFE branch `cambridge-jenkins`.
Publish the files before enabling the job. The first build registers parameters
and prints a plan. Subsequent builds use **Build with Parameters**.

Enter one whitespace-separated row per experiment in EXPERIMENTS, for example

    CHERID_eval_Reloaded_objid_lsoq bluespec_cheri P3 All
    super_eval bluespec_vanilla P3 401.bzip2

Columns are Toooba branch, implementation, processor and SPEC selection.
Use the exact synthesis axis spelling. A SPEC selection does not filter MiBench.
The dry run checks row syntax only. It cannot verify artefact availability.
Set RUN_FPGA to run rows sequentially. The first failed row stops the build.

## Before a hardware run

* Check that Jenkins can read BESSPIN-GFE and cheribuild, and that the Git
  credential ID for cheri-evaluation matches the controller.
* Check Copy Artifact permissions and confirm the exact P3 combination in
  gfe-synth-experimental has a successful build with design_1.bit and design_1.ltx.
  This job consumes the latest successful outputs and never triggers synthesis.
* Use a vcu118 agent with exclusive board access, Vivado 2019.1 and the legacy
  test environment. Confirm the old job cannot use the same board concurrently.
  This pipeline serialises its own builds only. It does not kill host processes.
* Start with one row. Check boot, DHCP, SSH and result collection. The runner
  uses an ephemeral key and a per-run known_hosts file for the fresh test OS.

Each run-N archive contains experiment.txt, the boot log and per-suite CSVs
when available. The manifest records the runner checkout, test repository
revisions and design hashes. Recover the Toooba revision from synthesis records.

## Repeating a run

CHERIBSD_BRANCH selects dev (default) or dev-nocloadtags. CHERIBSD_BUILD
and SYNTH_BUILD take positive build numbers, or blank for latest successful.
Both apply to every row. An unavailable pinned build fails without fallback.
For the historical comparison use dev-nocloadtags, 8 and 662 respectively
with the default experiment. The manifest includes the compressed kernel hash.
Other inputs continue to follow their latest successful builds or main branches.

## Building a Toooba fork

To build from another Toooba fork, set `TOOOBA_REPOSITORY` to the GitHub
`OWNER/REPO` and enter a plain branch name in `TOOOBA_BRANCH`. For a private
repository, select a Jenkins **Username with password** credential by entering
its ID in `TOOOBA_CREDENTIAL_ID`. Store the GitHub username as the username and
a token with read access to that repository as the password. Leave both fields
blank to use the public CTSRD-CHERI/Toooba repository with no token.
The existing `branch@owner` shorthand remains available for public forks.
