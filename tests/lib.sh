# shellcheck shell=bash
# Copyright (C) 2026 Gernot Tutner
# SPDX-License-Identifier: GPL-3.0-or-later
# Test environment for tests/run.sh. Sourced, not run.
#
# Every test runs in a subshell with its own temporary HOME, a stub `pass`
# first on PATH and fake stores. The user's real store, config, keys and
# install are never reachable: HOME is replaced, the user's own PATH entries
# are dropped, system config is off, prompts are off.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

setup() {
    T=$(mktemp -d "${TMPDIR:-/tmp}/gcpa-test.XXXXXX")
    trap cleanup EXIT

    unset XDG_CONFIG_HOME GIT_DIR GIT_WORK_TREE GIT_CONFIG GIT_CONFIG_PARAMETERS \
          GIT_CONFIG_COUNT GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM SSH_ASKPASS \
          PASSWORD_STORE_GPG_OPTS LOCKED GPG_WARN EMPTY_FIRST
    # The user's own PATH entries go, ~/.local/bin above all: install.sh finds
    # an install by searching PATH and would update the user's real one.
    local dir real_home=${HOME:?} keep=
    local -a dirs
    IFS=: read -r -a dirs <<< "$PATH"
    for dir in "${dirs[@]}"; do
        case "$dir" in "$real_home"|"$real_home"/*|"") continue ;; esac
        keep="${keep:+$keep:}$dir"
    done
    PATH=$keep
    export HOME=$T/home
    export GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=false LC_ALL=C
    export GIT_CEILING_DIRECTORIES=$T
    export PASS_LOG=$T/pass.log
    # Deliberately wrong: the helper must use the store pinned in git config.
    export PASSWORD_STORE_DIR=$T/wrong-store

    # The scripts under test sit where install.sh puts them.
    mkdir -p "$HOME/.local/bin" "$T/bin"
    ln -s "$ROOT/git-credential-gtn-pass-agent" "$ROOT/git-gtn-pass-agent" "$HOME/.local/bin/"
    install -m 0755 "$ROOT/tests/stub-pass" "$T/bin/pass"
    export PATH="$T/bin:$HOME/.local/bin:$PATH"
    if [ "$(command -v pass)" != "$T/bin/pass" ]; then
        echo "stub pass is not first on PATH; refusing to run" >&2
        exit 1
    fi
    # No copy of this project outside the test directory may be on PATH: a
    # test that runs install.sh would update it.
    IFS=: read -r -a dirs <<< "$PATH"
    for dir in "${dirs[@]}"; do
        case "$dir" in "$T"/*) continue ;; esac
        if grep -lsF https://github.com/gernottutner-net/git-credential-pass-agent "$dir"/git-credential-* >/dev/null; then
            echo "an install of this project is on PATH in $dir; refusing to run" >&2
            exit 1
        fi
    done

    # Stores live one level below ~/.password-store, which itself is no store.
    make_store "$HOME/.password-store/good" tok/a tok/b -dash
    make_store "$HOME/.password-store/other" tok/a
    make_store "$T/wrong-store" tok/a

    git config --global user.name test
    git config --global user.email test@example.com
    git config --global init.defaultBranch main
    git config --global credential.passStore '~/.password-store/good'
    git config --global credential.https://github.com.helper gtn-pass-agent
    git config --global credential.https://gitlab.example.com.helper gtn-pass-agent
}

cleanup() {
    if [ -f "$T/pids" ]; then
        while read -r pid; do kill "$pid" 2>/dev/null; done < "$T/pids"
        wait 2>/dev/null
    fi
    rm -rf "$T"
}

# make_store DIR ENTRY...: a store with a .gpg-id and empty entry files.
make_store() {
    local dir=$1; shift
    mkdir -p "$dir"
    echo "test@example.com" > "$dir/.gpg-id"
    local e
    for e in "$@"; do
        mkdir -p "$(dirname "$dir/$e")"
        : > "$dir/$e.gpg"
    done
}

# new_repo DIR [ENTRY]: a repository, optionally with a plain passEntry.
new_repo() {
    git init -q "$1"
    [ -z "${2:-}" ] || git -C "$1" config credential.passEntry "$2"
}

# helper DIR PROTO HOST [EXTRA_LINE...]: run the helper's `get` in DIR.
# Sets OUT, ERR, RC.
helper() {
    local dir=$1 proto=$2 host=$3; shift 3
    local req
    req=$(printf 'protocol=%s\nhost=%s\n' "$proto" "$host"; printf '%s\n' "$@")
    OUT=$(cd "$dir" && printf '%s\n\n' "$req" | git-credential-gtn-pass-agent get 2>"$T/err")
    RC=$?
    ERR=$(cat "$T/err")
}

# fill DIR PROTO HOST [EXTRA_LINE...]: the same through `git credential fill`.
fill() {
    local dir=$1 proto=$2 host=$3; shift 3
    local req
    req=$(printf 'protocol=%s\nhost=%s\n' "$proto" "$host"; printf '%s\n' "$@")
    OUT=$(cd "$dir" && printf '%s\n\n' "$req" | git credential fill 2>"$T/err")
    RC=$?
    ERR=$(cat "$T/err")
}

need_python() {
    command -v python3 >/dev/null 2>&1 || skip "python3 not found"
}

# start_server NAME [ARG...]: start tests/http_server.py; sets PORT_<NAME>.
# Its decoded Authorization headers are logged to $T/NAME.log.
start_server() {
    local name=$1; shift
    : > "$T/$name.log"
    python3 "$ROOT/tests/http_server.py" --port-file "$T/$name.port" \
        --log "$T/$name.log" "$@" &
    echo $! >> "$T/pids"
    local i
    for i in $(seq 50); do
        [ -s "$T/$name.port" ] && break
        sleep 0.1
    done
    [ -s "$T/$name.port" ] || fail "server $name did not start"
    printf -v "PORT_$name" '%s' "$(cat "$T/$name.port")"
}

# serve_repo DIR: a bare repository with one commit, ready for dumb HTTP.
serve_repo() {
    local src=$T/src
    git init -q "$src"
    git -C "$src" commit -q --allow-empty -m init
    git clone -q --bare "$src" "$1"
    git -C "$1" update-server-info
}

fail() { printf '    %s\n' "$*" >&2; exit 1; }
skip() { printf '    skipped: %s\n' "$*" >&2; exit 77; }

assert_eq() { [ "$1" = "$2" ] || fail "expected [$2], got [$1]${3:+ ($3)}"; }
assert_has() { case "$1" in *"$2"*) ;; *) fail "missing [$2] in: [$1]${3:+ ($3)}" ;; esac; }
assert_lacks() { case "$1" in *"$2"*) fail "unexpected [$2] in: [$1]${3:+ ($3)}" ;; esac; }
