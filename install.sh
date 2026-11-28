#!/usr/bin/env bash
# Install git-credential-gtn-pass-agent and git-gtn-pass-agent into ~/.local/bin and
# the agent rules into ~/.local/share/git-credential-gtn-pass-agent/, then report
# what is missing.
#
#   ./install.sh [<host>...]          install, then report; e.g. github.com
#   ./install.sh --check [<host>...]  report drift and prerequisites; copies nothing
#
# It never edits ~/.gitconfig or any other configuration: registrations are
# the user's decision, so it prints the commands instead. It replaces only
# earlier copies of this project; if a path holds anything else, it installs
# nothing.
#
# https://github.com/gernottutner-net/git-credential-pass-agent
#
# Copyright (C) 2026 Gernot Tutner
# SPDX-License-Identifier: GPL-3.0-or-later

set -uo pipefail

SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BIN="${HOME:?}/.local/bin"
SHARE="${HOME:?}/.local/share/git-credential-gtn-pass-agent"
SCRIPTS="git-credential-gtn-pass-agent git-gtn-pass-agent"
RULES=AGENT-RULES.md

check_only=0
hosts=()
for arg in "$@"; do
    case "$arg" in
        --check) check_only=1 ;;
        -h|--help) sed -n '2,12s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; exit 0 ;;
        -*) echo "install.sh: unknown option $arg" >&2; exit 2 ;;
        *) arg=${arg#https://}; hosts+=("${arg%/}") ;;
    esac
done

status=0
note() { printf '  %-11s %s\n' "$1" "$2"; }
miss() { note "$1" "$2"; status=1; }
version_of() { sed -n 's/^VERSION=//p' "$1" 2>/dev/null; }
digest() { sha256sum < "$1" | cut -d' ' -f1; }

# dest NAME: where a file of this project is installed.
dest() { if [ "$1" = "$RULES" ]; then echo "$SHARE/$1"; else echo "$BIN/$1"; fi; }

# Every file of this project names the project's URL; a file without it is
# someone else's and is never overwritten.
URL=https://github.com/gernottutner-net/git-credential-pass-agent

# state NAME: what sits where NAME is installed.
#   missing | same | ours (an other version or edited copy) | link | dir | foreign
state() {
    local d
    d=$(dest "$1")
    if [ -L "$d" ]; then echo link
    elif [ -d "$d" ]; then echo dir
    elif [ ! -e "$d" ]; then echo missing
    elif [ ! -f "$d" ]; then echo foreign
    elif [ "$(digest "$SRC/$1")" = "$(digest "$d")" ]; then echo same
    elif grep -qF "$URL" "$d" 2>/dev/null; then echo ours
    else echo foreign
    fi
}

# refusal NAME STATE: why NAME is not installed over what is there.
refusal() {
    local d
    d=$(dest "$1")
    case $2 in
        link) echo "$d is a symlink to $(readlink "$d")" ;;
        dir) echo "$d is a directory" ;;
        foreign) echo "$d is not from this project" ;;
    esac
}

if [ "$check_only" -eq 1 ]; then
    echo "Installed copies:"
    for f in $SCRIPTS $RULES; do
        d=$(dest "$f")
        st=$(state "$f")
        case $st in
            missing) miss "$f" "NOT INSTALLED" ;;
            same) note "$f" "in sync" ;;
            ours)
                v=
                [ "$f" = "$RULES" ] || v=" (installed $(version_of "$d"), here $(version_of "$SRC/$f"))"
                miss "$f" "DIFFERS from this checkout$v" ;;
            *) miss "$f" "IN THE WAY: $(refusal "$f" "$st")" ;;
        esac
    done
    [ "$status" -eq 0 ] ||
        echo "  Running ./install.sh replaces installed copies of this project; keep any change made to them in place first."
else
    # Decide for all three files first: either all are installed or none.
    blocked=()
    for f in $SCRIPTS $RULES; do
        case $(state "$f") in link|dir|foreign) blocked+=("$f") ;; esac
    done
    if [ "${#blocked[@]}" -gt 0 ]; then
        echo "Nothing installed; these paths are taken by something that is not a copy of this project:"
        for f in "${blocked[@]}"; do
            miss refused "$(refusal "$f" "$(state "$f")")"
        done
        echo "  Move them away if they are not needed, then run ./install.sh again."
    else
        mkdir -p "${BIN:?}" "${SHARE:?}"
        for f in $SCRIPTS $RULES; do
            d=$(dest "$f")
            st=$(state "$f")
            old=$(version_of "$d")
            mode=0755; [ "$f" = "$RULES" ] && mode=0644
            install -m "$mode" "$SRC/$f" "$d"
            new=$(version_of "$d")
            case $st in
                missing) echo "installed: $d${new:+ ($new)}" ;;
                same) echo "unchanged: $d${new:+ ($new)}" ;;
                ours) echo "replaced:  $d${new:+ ($old -> $new)}" ;;
            esac
        done
    fi
fi

echo
echo "Prerequisites:"
gv=$(git --version 2>/dev/null | awk '{print $3}')
if [ -z "$gv" ]; then
    miss git "MISSING"
elif printf '2.34\n%s\n' "$gv" | sort -V -C; then
    note git "$gv"
else
    miss git "$gv, needs 2.34 or later"
fi
if command -v pass >/dev/null 2>&1; then
    pv=$(pass version 2>/dev/null | sed -n 's/.*v\([0-9][0-9.]*\).*/\1/p' | head -n 1)
    note pass "${pv:-found, version unknown}"
else
    miss pass "MISSING"
fi

# git dispatches the helper by name from PATH: `gtn-pass-agent` runs
# `git-credential-gtn-pass-agent`. Installed is not the same as found.
for f in $SCRIPTS; do
    found=$(command -v "$f" 2>/dev/null || true)
    if [ "$found" = "$BIN/$f" ]; then
        note PATH "$f resolves to $BIN/$f"
    elif [ -n "$found" ]; then
        miss PATH "$f resolves to $found, not $BIN/$f: put $BIN first on PATH"
    else
        miss PATH "$f is not on PATH: add $BIN to PATH"
    fi
done

store=$(git config --global --type=path --get credential.passStore 2>/dev/null || true)
if [ -n "$store" ]; then
    src=credential.passStore
else
    store=$HOME/.password-store; src="default; credential.passStore is not set"
fi
store=${store%/}
if [ ! -d "$store" ]; then
    miss store "$store ($src) does not exist"
    echo "              set it: git config --global credential.passStore <path of the store>"
elif [ ! -f "$store/.gpg-id" ]; then
    note store "$store ($src) has no .gpg-id"
    echo "              If your store is a subdirectory, pin it, or every lookup fails:"
    echo "                git config --global credential.passStore <path of the store>"
    echo "              Fine as it is if the entries sit in sub-stores and are named with their prefix."
else
    note store "$store ($src)"
fi

storing=$(git config --global --get-all credential.helper 2>/dev/null |
          grep -E '^(store|cache|libsecret|osxkeychain|wincred|manager|manager-core)( |$)' || true)
[ -z "$storing" ] ||
    miss helpers "a storing helper applies to every host: $(echo "$storing" | tr '\n' ' ')- it records the tokens this helper hands out"

echo
echo "Registrations in ~/.gitconfig:"
registered=$(git config --global --get-regexp '^credential\..+\.helper$' 2>/dev/null |
             awk '$2 == "gtn-pass-agent" { k = $1; sub(/^credential\./, "", k); sub(/\.helper$/, "", k); print k }')
missing=()
for h in "${hosts[@]}"; do
    if printf '%s\n' "$registered" | grep -qxF "https://$h"; then
        note "https://$h" "registered"
    else
        miss "https://$h" "NOT registered"; missing+=("$h")
    fi
done
if [ "${#hosts[@]}" -eq 0 ]; then
    if [ -n "$registered" ]; then
        printf '%s\n' "$registered" | while read -r u; do note "$u" registered; done
    else
        note "(none)" "name your hosts as arguments, e.g. ./install.sh github.com"
    fi
fi
if [ "${#missing[@]}" -gt 0 ]; then
    echo "  Register per host, not as a bare credential.helper, which would run it for every HTTPS remote:"
    for h in "${missing[@]}"; do
        echo "    git config --global credential.https://$h.helper gtn-pass-agent"
    done
fi

echo
echo "Agent rules:"
if grep -qsF "@$SHARE/$RULES" "$HOME/.claude/CLAUDE.md" ||
   grep -qsF "@~/.local/share/git-credential-gtn-pass-agent/$RULES" "$HOME/.claude/CLAUDE.md"; then
    note imported "in ~/.claude/CLAUDE.md"
else
    echo "  To load them into every Claude Code session, add this line to ~/.claude/CLAUDE.md:"
    echo "    @~/.local/share/git-credential-gtn-pass-agent/$RULES"
    echo "  Other agents: point them at $SHARE/$RULES"
fi

echo
echo "Per repository, name its entry (nothing is derived), then check:"
echo "  git config credential.https://<host>.passEntry <entry>"
echo "  git gtn-pass-agent check"

exit "$status"
