#!/usr/bin/env bash
# Install the credential helper and its companion command into <prefix>/bin and
# the agent rules into <prefix>/share/git-credential-<name>/, then report what
# is missing.
#
#   ./install.sh [<option>...] [<host>...]          install, then report
#   ./install.sh --check [<option>...] [<host>...]  report drift; copies nothing
#
#   --name <name>    command name; default gtn-pass-agent. Installs
#                    git-credential-<name> and git-<name>; register it as <name>.
#                    Lowercase letters, digits and hyphens.
#   --prefix <dir>   installs into <dir>/bin and <dir>/share; default ~/.local
#   <host>           e.g. github.com: list the credential helpers git runs for it
#
# Run again without options, it updates the install it finds on PATH.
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
DEFAULT_NAME=gtn-pass-agent
DEFAULT_PREFIX="${HOME:?}/.local"
RULES=AGENT-RULES.md

# Every file of this project names the project's URL; a file without it is
# someone else's and is never overwritten.
URL=https://github.com/gernottutner-net/git-credential-pass-agent

usage_error() { echo "install.sh: $1" >&2; exit 2; }
valid_name() { [[ $1 =~ ^[a-z0-9][a-z0-9-]*$ ]]; }

check_only=0
name= name_set=
prefix= prefix_set=
hosts=()
while [ $# -gt 0 ]; do
    case "$1" in
        --check) check_only=1 ;;
        --name) [ $# -ge 2 ] || usage_error "--name needs a value"; name=$2 name_set=1; shift ;;
        --name=*) name=${1#--name=} name_set=1 ;;
        --prefix) [ $# -ge 2 ] || usage_error "--prefix needs a value"; prefix=$2 prefix_set=1; shift ;;
        --prefix=*) prefix=${1#--prefix=} prefix_set=1 ;;
        -h|--help) sed -n '2,20s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; exit 0 ;;
        -*) usage_error "unknown option $1" ;;
        *) h=${1#https://}; hosts+=("${h%/}") ;;
    esac
    shift
done

if [ -n "$name_set" ] && ! valid_name "$name"; then
    usage_error "--name '$name': use lowercase letters, digits and hyphens, not starting with a hyphen"
fi
if [ -n "$prefix_set" ]; then
    case "$prefix" in "~"|"~/"*) prefix=$HOME${prefix#\~} ;; esac
    case "$prefix" in /*) ;; *) usage_error "--prefix '$prefix': give an absolute path" ;; esac
    while [ "$prefix" != / ] && [ "${prefix%/}" != "$prefix" ]; do prefix=${prefix%/}; done
fi

status=0
note() { printf '  %-11s %s\n' "$1" "$2"; }
miss() { note "$1" "$2"; status=1; }
# The scripts carry VERSION=x.y.z; the rules a line Version: <n> of their own,
# raised only when the rules change.
version_of() { sed -n 's/^VERSION=//p; s/^Version: //p' "$1" 2>/dev/null; }
digest() { sha256sum < "$1" | cut -d' ' -f1; }

# --- which install ----------------------------------------------------------
# An install is found by searching PATH, not through a state file: a file
# <prefix>/bin/git-credential-<name> that names the project's URL. An install
# whose bin directory is not on PATH is not found; git could not run it either.

# found_installs: one line "<name><TAB><prefix>" per install on PATH.
found_installs() {
    local dir f n p seen=$'\n'
    local -a dirs
    IFS=: read -r -a dirs <<< "$PATH"
    for dir in "${dirs[@]}"; do
        case "$dir" in /bin|/bin/|/*/bin|/*/bin/) dir=${dir%/} ;; *) continue ;; esac
        case "$seen" in *$'\n'"$dir"$'\n'*) continue ;; esac
        seen="$seen$dir"$'\n'
        for f in "$dir"/git-credential-*; do
            [ -f "$f" ] && [ ! -L "$f" ] || continue
            n=${f##*/git-credential-}
            valid_name "$n" && grep -qF "$URL" "$f" 2>/dev/null || continue
            p=${dir%/bin}
            printf '%s\t%s\n' "$n" "${p:-/}"
        done
    done
}

paths_of() {  # paths_of NAME PREFIX: the three installed paths
    local p=${2%/}
    printf '%s\n' "$p/bin/git-credential-$1" "$p/bin/git-$1" "$p/share/git-credential-$1/$RULES"
}

# removal NAME PREFIX: the commands that remove an install; prints, never runs.
removal() {
    local p rm=() d="${2%/}/share/git-credential-$1"
    while IFS= read -r p; do [ -e "$p" ] && rm+=("$p"); done < <(paths_of "$1" "$2")
    [ "${#rm[@]}" -eq 0 ] || { printf '    rm --'; printf ' %q' "${rm[@]}"; echo; }
    [ ! -d "$d" ] || echo "    rmdir -- $(printf '%q' "$d")"
}

mapfile -t found < <(found_installs)
conflict=
updating=
if [ "${#found[@]}" -gt 1 ]; then
    conflict=several
elif [ "${#found[@]}" -eq 1 ]; then
    IFS=$'\t' read -r found_name found_prefix <<< "${found[0]}"
    # An option not given takes the found install's value.
    [ -n "$name_set" ] || name=$found_name
    [ -n "$prefix_set" ] || prefix=$found_prefix
    if [ "$name" = "$found_name" ] && [ "$prefix" = "$found_prefix" ]; then
        updating=1
    else
        conflict=other
    fi
fi
NAME=${name:-$DEFAULT_NAME}
PREFIX=${prefix:-$DEFAULT_PREFIX}
BIN="${PREFIX%/}/bin"
SHARE="${PREFIX%/}/share/git-credential-$NAME"

# The rules name the command an agent is to run. They are installed with the
# installed name in place of gtn-pass-agent; the scripts are copied unchanged
# and take their names from their file names.
TMP=$(mktemp -d)
trap 'rm -rf "${TMP:?}"' EXIT
sed "s/gtn-pass-agent/$NAME/g" "$SRC/$RULES" > "$TMP/$RULES"

FILES="helper command rules"
src_of() {
    case $1 in
        helper) echo "$SRC/git-credential-gtn-pass-agent" ;;
        command) echo "$SRC/git-gtn-pass-agent" ;;
        rules) echo "$TMP/$RULES" ;;
    esac
}
dest() {
    case $1 in
        helper) echo "$BIN/git-credential-$NAME" ;;
        command) echo "$BIN/git-$NAME" ;;
        rules) echo "$SHARE/$RULES" ;;
    esac
}
label() { local d; d=$(dest "$1"); echo "${d##*/}"; }

# state FILE: what sits where FILE is installed.
#   missing | same | ours (an other version or edited copy) | link | dir | foreign
state() {
    local d
    d=$(dest "$1")
    if [ -L "$d" ]; then echo link
    elif [ -d "$d" ]; then echo dir
    elif [ ! -e "$d" ]; then echo missing
    elif [ ! -f "$d" ]; then echo foreign
    elif [ "$(digest "$(src_of "$1")")" = "$(digest "$d")" ]; then echo same
    elif grep -qF "$URL" "$d" 2>/dev/null; then echo ours
    else echo foreign
    fi
}

# refusal FILE STATE: why FILE is not installed over what is there.
refusal() {
    local d
    d=$(dest "$1")
    case $2 in
        link) echo "$d is a symlink to $(readlink "$d")" ;;
        dir) echo "$d is a directory" ;;
        foreign) echo "$d is not from this project" ;;
    esac
}

# report_conflict: the installs found and how to remove them.
report_conflict() {
    local n p
    if [ "$conflict" = several ]; then
        echo "  Several installs of this project are on PATH; keep one:"
    else
        echo "  An install of this project is on PATH under another name or prefix:"
    fi
    for line in "${found[@]}"; do
        IFS=$'\t' read -r n p <<< "$line"
        miss found "$p/bin/git-credential-$n (--name $n --prefix $p)"
    done
    if [ "$conflict" = several ]; then
        echo "  Remove the others, then run ./install.sh again; it updates the one left."
        for line in "${found[@]}"; do
            IFS=$'\t' read -r n p <<< "$line"
            echo "  To remove $p/bin/git-credential-$n:"
            removal "$n" "$p"
        done
    else
        echo "  You asked for --name $NAME --prefix $PREFIX. To move the install, remove the old one, then run ./install.sh again:"
        removal "$found_name" "$found_prefix"
        echo "  Its registrations (credential.<url>.helper $found_name) and agent rules import name the old install."
        echo "  To update the old install instead, run ./install.sh without --name and --prefix."
    fi
    # Which install the rest of the report is about is unsettled; it stops here.
    exit 1
}

if [ -n "$conflict" ]; then
    if [ "$check_only" -eq 1 ]; then echo "Installed copies:"; else echo "Nothing installed."; fi
    report_conflict
fi

if [ "$check_only" -eq 1 ]; then
    echo "Installed copies:"
    [ -z "$updating" ] || note found "install at $BIN (--name $NAME --prefix $PREFIX)"
    for f in $FILES; do
        d=$(dest "$f")
        st=$(state "$f")
        case $st in
            missing) miss "$(label "$f")" "NOT INSTALLED" ;;
            same) note "$(label "$f")" "in sync" ;;
            ours) miss "$(label "$f")" "DIFFERS from this checkout (installed $(version_of "$d"), here $(version_of "$(src_of "$f")"))" ;;
            *) miss "$(label "$f")" "IN THE WAY: $(refusal "$f" "$st")" ;;
        esac
    done
    [ "$status" -eq 0 ] ||
        echo "  Running ./install.sh replaces installed copies of this project; keep any change made to them in place first."
else
    [ -z "$updating" ] || echo "updating the install found at $BIN (--name $NAME --prefix $PREFIX)"
    # Decide for all three files first: either all are installed or none.
    blocked=()
    for f in $FILES; do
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
        for f in $FILES; do
            d=$(dest "$f")
            st=$(state "$f")
            old=$(version_of "$d")
            mode=0755; [ "$f" = rules ] && mode=0644
            install -m "$mode" "$(src_of "$f")" "$d"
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

# git dispatches the helper by name from PATH: registered as <name>, it runs
# `git-credential-<name>`. Installed is not the same as found. Not installed
# is not a PATH problem either: before the first install, or under --check,
# the advice is to install, plus the PATH fix only if $BIN is not on PATH.
bin_on_path() {
    local dir
    local -a dirs
    IFS=: read -r -a dirs <<< "$PATH"
    for dir in "${dirs[@]}"; do
        [ "$dir" = / ] || dir=${dir%/}
        [ "$dir" = "$BIN" ] && return 0
    done
    return 1
}
install_cmd=./install.sh
[ "$NAME" = "$DEFAULT_NAME" ] || install_cmd="$install_cmd --name $NAME"
[ "$PREFIX" = "$DEFAULT_PREFIX" ] || install_cmd="$install_cmd --prefix $(printf '%q' "$PREFIX")"
for f in helper command; do
    c=$(label "$f")
    found_at=$(command -v "$c" 2>/dev/null || true)
    if [ "$found_at" = "$BIN/$c" ]; then
        note PATH "$c resolves to $BIN/$c"
    elif [ ! -f "$BIN/$c" ]; then
        if bin_on_path; then
            miss PATH "$c is not installed in $BIN, which is on PATH: run $install_cmd"
        else
            miss PATH "$c is not installed in $BIN, and $BIN is not on PATH: run $install_cmd, then add $BIN to PATH"
        fi
    elif [ -n "$found_at" ]; then
        miss PATH "$c resolves to $found_at, not $BIN/$c: put $BIN first on PATH"
    else
        miss PATH "$c is not on PATH: add $BIN to PATH"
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

# --- credential helpers per host ---------------------------------------------
# The helpers git runs for https://<host>, from system and global config in the
# order git runs them. Repository config is left out: install.sh is about no
# one repository. matches and helper_kind are the same as in git-gtn-pass-agent
# (tests/run.sh compares them), so both report the same helpers.

# matches PATTERN URL: does a credential.<PATTERN>.* key apply to URL?
# Asks git itself, through --get-urlmatch on a one-entry config file, so the
# answer follows git's own URL matching. An empty pattern applies everywhere.
matches() {
    [ -n "$1" ] || return 0
    local f rc
    f=$(mktemp)
    printf '[credential "%s"]\n\tx = 1\n' "$(printf '%s' "$1" | sed 's/[\\"]/\\&/g')" > "$f"
    git config --file "$f" --get-urlmatch credential.x "$2" >/dev/null 2>&1
    rc=$?
    rm -f "$f"
    return $rc
}

# helper_kind VALUE: ours, storing or other.
helper_kind() {
    local base=${1%% *}
    case "$base" in '!'*) echo other; return ;; esac
    base=${base##*/}
    base=${base#git-credential-}
    case "$base" in
        "$NAME") echo ours ;;
        store|cache|libsecret|osxkeychain|wincred|manager|manager-core|gnome-keyring) echo storing ;;
        *) echo other ;;
    esac
}

# helpers_for URL: sets hvals and hfrom to the helpers that apply to URL; an
# empty URL takes only the bare credential.helper, which applies to every URL.
# An empty value resets the list, as it does for git.
helpers_for() {
    local scope origin kv key val sub
    hvals=() hfrom=()
    while IFS= read -r -d '' scope && IFS= read -r -d '' origin && IFS= read -r -d '' kv; do
        case "$scope" in system|global) ;; *) continue ;; esac
        key=${kv%%$'\n'*}
        val=${kv#*$'\n'}
        [ "$val" != "$kv" ] || val=
        sub=${key#credential.}
        sub=${sub%.helper}
        [ "$key" != credential.helper ] || sub=
        if [ -z "$1" ]; then [ -z "$sub" ] || continue; else matches "$sub" "$1" || continue; fi
        if [ -z "$val" ]; then hvals=() hfrom=(); continue; fi
        hvals+=("$val") hfrom+=("$origin ($key)")
    done < <(git config --null --show-scope --show-origin --get-regexp '^credential\.(.*\.)?helper$' 2>/dev/null)
}

echo
missing=()
any_storing=
if [ "${#hosts[@]}" -gt 0 ]; then
    echo "Credential helpers per host, from system and global config, in the order git runs them:"
    for h in "${hosts[@]}"; do
        u=https://$h
        helpers_for "$u"
        n_ours=0 before=
        for i in "${!hvals[@]}"; do
            case $(helper_kind "${hvals[$i]}") in
                ours)
                    n_ours=$((n_ours + 1))
                    note "$u" "helper ${hvals[$i]}, from ${hfrom[$i]}"
                    ;;
                storing)
                    any_storing=1
                    miss "$u" "STORING helper ${hvals[$i]}, from ${hfrom[$i]}"
                    ;;
                other)
                    [ "$n_ours" -gt 0 ] || before="$before ${hvals[$i]}"
                    note "$u" "helper ${hvals[$i]}, from ${hfrom[$i]}"
                    ;;
            esac
        done
        if [ "$n_ours" -eq 0 ]; then
            miss "$u" "NOT registered"; missing+=("$h")
        else
            note "$u" "registered"
            [ "$n_ours" -eq 1 ] ||
                note "$u" "warning: $NAME is registered $n_ours times; remove the duplicates"
            [ -z "$before" ] ||
                note "$u" "warning: $NAME runs after:$before; an answer from those wins"
        fi
    done
    [ -z "$any_storing" ] ||
        echo "  Remove the storing helpers for these hosts: they record the tokens this helper hands out and can hand them to other repositories."
else
    helpers_for ""
    storing=()
    for i in "${!hvals[@]}"; do
        [ "$(helper_kind "${hvals[$i]}")" != storing ] || storing+=("${hvals[$i]}")
    done
    [ "${#storing[@]}" -eq 0 ] ||
        miss helpers "a storing helper applies to every host: ${storing[*]} - it records the tokens this helper hands out"
    echo "Registrations of $NAME in ~/.gitconfig:"
    registered=$(git config --global --get-regexp '^credential\..+\.helper$' 2>/dev/null |
                 awk -v n="$NAME" '$2 == n { k = $1; sub(/^credential\./, "", k); sub(/\.helper$/, "", k); print k }')
    if [ -n "$registered" ]; then
        printf '%s\n' "$registered" | while read -r u; do note "$u" registered; done
    else
        note "(none)" "name your hosts as arguments, e.g. ./install.sh github.com"
    fi
fi
if [ "${#missing[@]}" -gt 0 ]; then
    echo "  Register per host, not as a bare credential.helper, which would run it for every HTTPS remote:"
    for h in "${missing[@]}"; do
        echo "    git config --global credential.https://$h.helper $NAME"
    done
fi

echo
echo "Agent rules:"
case "$SHARE" in
    "$HOME"/*) import="@~/${SHARE#"$HOME"/}/$RULES" ;;
    *) import="@$SHARE/$RULES" ;;
esac
if grep -qsF "@$SHARE/$RULES" "$HOME/.claude/CLAUDE.md" ||
   grep -qsF "$import" "$HOME/.claude/CLAUDE.md"; then
    note imported "in ~/.claude/CLAUDE.md"
else
    echo "  To load them into every Claude Code session, add this line to ~/.claude/CLAUDE.md:"
    echo "    $import"
    echo "  Other agents: point them at $SHARE/$RULES"
fi
echo "  They tell agents to run 'git $NAME check' when git authentication fails."

echo
echo "Per repository, name its entry (nothing is derived), then check:"
echo "  git config credential.https://<host>.passEntry <entry>"
echo "  git $NAME check"

exit "$status"
