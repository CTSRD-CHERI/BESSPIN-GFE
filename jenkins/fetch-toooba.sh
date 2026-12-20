#!/usr/bin/env bash
set -euo pipefail

core=bluespec-processors/P3/Toooba
branch=${TOOOBA_BRANCH%%@*}
repository=${TOOOBA_REPOSITORY:-}
git check-ref-format "refs/heads/$branch"

if [[ -z $repository && $TOOOBA_BRANCH == *@* ]]; then
    repository="${TOOOBA_BRANCH#*@}/Toooba"
fi
repository=${repository:-CTSRD-CHERI/Toooba}
if [[ ! $repository =~ ^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]]; then
    echo 'Toooba repository must be a GitHub OWNER/REPO' >&2
    exit 2
fi
remote="https://github.com/$repository.git"
git submodule update --init --force -- "$core"

if [[ -n ${TOOOBA_GITHUB_TOKEN:-} ]]; then
    askpass=$(mktemp)
    trap 'rm -f -- "$askpass"' EXIT
    cat > "$askpass" <<'ASKPASS'
#!/bin/sh
case "$1" in
    Username*) printf '%s\n' "$TOOOBA_GITHUB_USER" ;;
    Password*) printf '%s\n' "$TOOOBA_GITHUB_TOKEN" ;;
    *) exit 1 ;;
esac
ASKPASS
    chmod 700 "$askpass"
    LC_ALL=C GIT_ASKPASS="$askpass" GIT_TERMINAL_PROMPT=0 \
        git -C "$core" -c credential.helper= -c http.followRedirects=false fetch "$remote" "refs/heads/$branch"
else
    GIT_TERMINAL_PROMPT=0 git -C "$core" fetch "$remote" "refs/heads/$branch"
fi

git -C "$core" checkout --detach FETCH_HEAD
git -C "$core" log -1 --oneline
printf '%s\n' "$repository" > toooba-repository.txt
