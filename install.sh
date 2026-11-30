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
# the user's decision, so it prints the commands instead, numbered under
# "To do" at the end. It replaces only earlier copies of this project; if a
# path holds anything else, it installs nothing.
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
GIT_TESTED=2.34
PASS_TESTED=1.7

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

# --- report -----------------------------------------------------------------
# The sections above "To do" only diagnose: one line per item, ok, warn or
# FAIL in a column of its own, as in `git gtn-pass-agent check`. Every FAIL
# adds a numbered step under "To do", every warn with a fix an item under
# "Optional". Commands appear only there, one per line, so they can be copied.
# "To do" comes last, so it is what stays on screen. Exit 1 if any FAIL.

status=0
# Colour only on a terminal; NO_COLOR or TERM=dumb turn it off. Pipes and
# agents get plain text.
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
    C_OK=$'\e[32m' C_WARN=$'\e[33m' C_FAIL=$'\e[1;31m' C_BOLD=$'\e[1m' C_OFF=$'\e[0m'
else
    C_OK= C_WARN= C_FAIL= C_BOLD= C_OFF=
fi

W=11  # width of the label column, set per section
# line STATUS LABEL [TEXT]: one report line; STATUS ok, warn, FAIL or empty.
line() {
    local c=
    case $1 in ok) c=$C_OK ;; warn) c=$C_WARN ;; FAIL) c=$C_FAIL; status=1 ;; esac
    if [ -n "${3:-}" ]; then
        printf '  %s%-5s%s %-*s %s\n' "$c" "$1" "${c:+$C_OFF}" "$W" "$2" "$3"
    else
        printf '  %s%-5s%s %s\n' "$c" "$1" "${c:+$C_OFF}" "$2"
    fi
}
# width LABEL...: the label column wide enough for all of them, at least 11.
width() { local l; W=11; for l in "$@"; do [ "${#l}" -le "$W" ] || W=${#l}; done; }

# disp PATH: PATH for reading, with ~ for the home directory. Commands keep
# the full path.
disp() {
    case $1 in
        "$HOME") echo "~" ;;
        "$HOME"/*) echo "~/${1#"$HOME"/}" ;;
        *) echo "$1" ;;
    esac
}

todo=() todo_cmds=()
# add_todo TEXT [COMMAND...]: a numbered step; TEXT may run over several lines.
add_todo() {
    local t=$1 i
    shift
    for i in "${!todo[@]}"; do [ "${todo[$i]}" != "$t" ] || return 0; done
    todo+=("$t")
    local IFS=$'\n'
    todo_cmds+=("$*")
}
optional=() optional_cmds=() optional_notes=()
# add_optional TEXT COMMAND [NOTE]
add_optional() { optional+=("$1"); optional_cmds+=("$2"); optional_notes+=("${3:-}"); }

# print_cmds LINES: commands, one per line, set off and in bold on a terminal.
print_cmds() {
    local c
    while IFS= read -r c; do
        [ -z "$c" ] || printf '      %s%s%s\n' "$C_BOLD" "$c" "$C_OFF"
    done <<< "$1"
}

# print_todo [norecheck]: the rule line, then the numbered steps or "Nothing to
# do." The last step is the install, if one is due: its own report is the check,
# and everything else can be done before it, so that report ends with "Nothing
# to do" instead of a new list. Otherwise the last step runs the report again.
print_todo() {
    local i t first rule
    echo
    printf -v rule '%72s' ''
    echo "${rule// /─}"
    if [ "${#todo[@]}" -eq 0 ] && [ -z "$install_step" ]; then
        echo "Nothing to do."
        return
    fi
    if [ -n "$install_step" ]; then
        add_todo "$install_step; its report should end with \"Nothing to do\":" "$install_again"
    elif [ -z "${1:-}" ]; then
        add_todo "Check again; it should end with \"Nothing to do\":" "$recheck_cmd"
    fi
    echo "${C_BOLD}To do, in this order:${C_OFF}"
    for i in "${!todo[@]}"; do
        echo
        first=1
        while IFS= read -r t; do
            if [ -n "$first" ]; then printf '  %d. %s\n' "$((i + 1))" "$t"; first=
            else printf '     %s\n' "$t"; fi
        done <<< "${todo[$i]}"
        [ -z "${todo_cmds[$i]}" ] || { echo; print_cmds "${todo_cmds[$i]}"; }
    done
}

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
    [ "${#rm[@]}" -eq 0 ] || { printf 'rm --'; printf ' %q' "${rm[@]}"; echo; }
    [ ! -d "$d" ] || echo "rmdir -- $(printf '%q' "$d")"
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

# The commands To do gives for running this script again: the options given
# where they differ from the defaults, and the hosts named.
install_cmd=./install.sh
[ "$NAME" = "$DEFAULT_NAME" ] || install_cmd="$install_cmd --name $NAME"
[ "$PREFIX" = "$DEFAULT_PREFIX" ] || install_cmd="$install_cmd --prefix $(printf '%q' "$PREFIX")"
hosts_q=
[ "${#hosts[@]}" -eq 0 ] || hosts_q=$(printf ' %q' "${hosts[@]}")
install_again="$install_cmd$hosts_q"
recheck_cmd="${install_cmd/.\/install.sh/./install.sh --check}$hosts_q"
install_step=  # the text of the install step, if one is due; print_todo puts it last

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
# vlabel FILE VERSION: the version as the report names it.
vlabel() {
    if [ -z "$2" ]; then echo "no version"
    elif [ "$1" = rules ]; then echo "rules version $2"
    else echo "$2"
    fi
}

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
    case $2 in
        link) echo "a symlink to $(readlink "$(dest "$1")")" ;;
        dir) echo "a directory" ;;
        foreign) echo "not from this project" ;;
    esac
}

# add_blocked FILE...: the steps for paths taken by something else.
add_blocked() {
    local f t="Move away what is in the way, if it is not needed; it is not a copy of this project:"
    for f in "$@"; do t="$t"$'\n'"  $(disp "$(dest "$f")"): $(refusal "$f" "$(state "$f")")"; done
    add_todo "$t"
    install_step="Then install"
}

# report_conflict: the installs found and how to remove them. Which install the
# rest of the report would be about is unsettled, so it stops here.
report_conflict() {
    local n p line
    if [ "$check_only" -eq 1 ]; then echo "Installed files, compared with this checkout:"; else echo "Nothing installed."; fi
    if [ "$conflict" = several ]; then
        echo "  Several installs of this project are on PATH; keep one:"
    else
        echo "  An install of this project is on PATH under another name or prefix:"
    fi
    W=5
    for line in "${found[@]}"; do
        IFS=$'\t' read -r n p <<< "$line"
        line FAIL found "$(disp "$p/bin/git-credential-$n") (--name $n --prefix $(disp "$p"))"
    done
    if [ "$conflict" = several ]; then
        for line in "${found[@]}"; do
            IFS=$'\t' read -r n p <<< "$line"
            add_todo "Unless it is the one to keep, remove $p/bin/git-credential-$n:" "$(removal "$n" "$p")"
        done
        add_todo "Then run the installer again; it updates the one left:" "./install.sh$hosts_q"
    else
        echo "  You asked for --name $NAME --prefix $(disp "$PREFIX")."
        echo "  Its registrations (credential.<url>.helper $found_name) and the agent rules import name the old install."
        echo "  To update the old install instead, run ./install.sh without --name and --prefix."
        add_todo "To move the install, remove the old one:" "$(removal "$found_name" "$found_prefix")"
        add_todo "Then install again:" "$install_again"
    fi
    print_todo norecheck
    exit 1
}

[ -z "$conflict" ] || report_conflict

# --- installed files ---------------------------------------------------------
fd=()
for f in $FILES; do fd+=("$(disp "$(dest "$f")")"); done
blocked=()
for f in $FILES; do
    case $(state "$f") in link|dir|foreign) blocked+=("$f") ;; esac
done

if [ "$check_only" -eq 1 ]; then
    [ -z "$updating" ] || echo "Install found on PATH: $(disp "$BIN") (--name $NAME --prefix $(disp "$PREFIX"))"
    echo "Installed files, compared with this checkout:"
    width "${fd[@]}"
    any_missing= any_ours=
    for f in $FILES; do
        d=$(dest "$f")
        st=$(state "$f")
        here=$(vlabel "$f" "$(version_of "$(src_of "$f")")")
        case $st in
            missing) line FAIL "$(disp "$d")" "not installed"; any_missing=1 ;;
            same) line ok "$(disp "$d")" "same as this checkout ($here)" ;;
            ours) line FAIL "$(disp "$d")" "older or edited: $(vlabel "$f" "$(version_of "$d")") installed, $here here"; any_ours=1 ;;
            *) line FAIL "$(disp "$d")" "in the way: $(refusal "$f" "$st")" ;;
        esac
    done
    if [ "${#blocked[@]}" -gt 0 ]; then
        add_blocked "${blocked[@]}"
    elif [ -n "$any_ours" ]; then
        install_step="Update the installed files (replaces edited copies; keep your changes first)"
    elif [ -n "$any_missing" ]; then
        install_step="Install the files"
    fi
else
    [ -z "$updating" ] || echo "Updating the install found at $(disp "$BIN") (--name $NAME --prefix $(disp "$PREFIX"))"
    width "${fd[@]}"
    # Decide for all three files first: either all are installed or none.
    if [ "${#blocked[@]}" -gt 0 ]; then
        echo "Nothing installed; these paths are taken by something that is not a copy of this project:"
        for f in "${blocked[@]}"; do
            line FAIL "$(disp "$(dest "$f")")" "in the way: $(refusal "$f" "$(state "$f")")"
        done
        add_blocked "${blocked[@]}"
    else
        echo "Installed files:"
        mkdir -p "${BIN:?}" "${SHARE:?}"
        for f in $FILES; do
            d=$(dest "$f")
            st=$(state "$f")
            old=$(version_of "$d")
            mode=0755; [ "$f" = rules ] && mode=0644
            install -m "$mode" "$(src_of "$f")" "$d"
            new=$(vlabel "$f" "$(version_of "$d")")
            case $st in
                missing) line ok "$(disp "$d")" "installed ($new)" ;;
                same) line ok "$(disp "$d")" "unchanged ($new)" ;;
                ours) line ok "$(disp "$d")" "replaced ($(vlabel "$f" "$old") -> $new)" ;;
            esac
        done
    fi
fi

# --- prerequisites -----------------------------------------------------------
# Below the tested versions it may still work: a warning, not a failure.
echo
echo "Prerequisites:"
W=11
gv=$(git --version 2>/dev/null | awk '{print $3}')
if [ -z "$gv" ]; then
    line FAIL git "missing"
    add_todo "Install git ($GIT_TESTED or later) from your distribution."
elif printf '%s\n%s\n' "$GIT_TESTED" "$gv" | sort -V -C; then
    line ok git "$gv (≥ $GIT_TESTED tested)"
else
    line warn git "$gv, not tested: this project is tested with git ≥ $GIT_TESTED"
fi
if command -v pass >/dev/null 2>&1; then
    pv=$(pass version 2>/dev/null | sed -n 's/.*v\([0-9][0-9.]*\).*/\1/p' | head -n 1)
    if [ -z "$pv" ]; then
        line warn pass "found, version unknown (≥ $PASS_TESTED tested)"
    elif printf '%s\n%s\n' "$PASS_TESTED" "$pv" | sort -V -C; then
        line ok pass "$pv (≥ $PASS_TESTED tested)"
    else
        line warn pass "$pv, not tested: this project is tested with pass ≥ $PASS_TESTED"
    fi
else
    line FAIL pass "missing"
    add_todo "Install pass ($PASS_TESTED or later) from your distribution."
fi

# git dispatches the helper by name from PATH: registered as <name>, it runs
# `git-credential-<name>`. Installed is not the same as found. Not installed
# is not a PATH problem either: the step to install comes from the files above.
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
path_todo=
for f in helper command; do
    c=$(label "$f")
    found_at=$(command -v "$c" 2>/dev/null || true)
    if [ "$found_at" = "$BIN/$c" ]; then
        line ok PATH "$c resolves to $(disp "$BIN/$c")"
    elif [ ! -f "$BIN/$c" ]; then
        if bin_on_path; then
            line FAIL PATH "$c is not installed in $(disp "$BIN"), which is on PATH"
        else
            line FAIL PATH "$c is not installed in $(disp "$BIN"), and $(disp "$BIN") is not on PATH"
            path_todo="Add $BIN to PATH, in your shell's startup file."
        fi
    elif [ -n "$found_at" ]; then
        line FAIL PATH "$c resolves to $(disp "$found_at"), not $(disp "$BIN/$c")"
        path_todo="Put $BIN before ${found_at%/*} on PATH, in your shell's startup file."
    else
        line FAIL PATH "$c is not on PATH"
        path_todo="Add $BIN to PATH, in your shell's startup file."
    fi
done
[ -z "$path_todo" ] || add_todo "$path_todo"

store=$(git config --global --type=path --get credential.passStore 2>/dev/null || true)
if [ -n "$store" ]; then
    src=credential.passStore
else
    store=$HOME/.password-store; src="default; credential.passStore is not set"
fi
store=${store%/}
if [ ! -d "$store" ]; then
    line FAIL store "$(disp "$store") ($src) does not exist"
    add_todo "Pin the store, if it lives elsewhere (or create it with pass init):" \
        "git config --global credential.passStore <path of the store>"
elif [ ! -f "$store/.gpg-id" ]; then
    line warn store "$(disp "$store") ($src) has no .gpg-id, see Optional"
    add_optional "Only if your store is a subdirectory of $(disp "$store"), pin it, or every lookup fails:" \
        "git config --global credential.passStore <path of the store>" \
        "Not needed if your entries sit in sub-stores and are named with their prefix."
else
    line ok store "$(disp "$store") ($src)"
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

# helpers_for URL: sets hvals, hkeys and hfiles to the helpers that apply to
# URL; an empty URL takes only the bare credential.helper, which applies to
# every URL. An empty value resets the list, as it does for git.
helpers_for() {
    local scope origin kv key val sub
    hvals=() hkeys=() hfiles=()
    while IFS= read -r -d '' scope && IFS= read -r -d '' origin && IFS= read -r -d '' kv; do
        case "$scope" in system|global) ;; *) continue ;; esac
        key=${kv%%$'\n'*}
        val=${kv#*$'\n'}
        [ "$val" != "$kv" ] || val=
        sub=${key#credential.}
        sub=${sub%.helper}
        [ "$key" != credential.helper ] || sub=
        if [ -z "$1" ]; then [ -z "$sub" ] || continue; else matches "$sub" "$1" || continue; fi
        if [ -z "$val" ]; then hvals=() hkeys=() hfiles=(); continue; fi
        hvals+=("$val") hkeys+=("$key") hfiles+=("${origin#file:}")
    done < <(git config --null --show-scope --show-origin --get-regexp '^credential\.(.*\.)?helper$' 2>/dev/null)
}

# add_storing_todo I: the step that removes storing helper I of helpers_for,
# from the file that sets it; sudo where that file is not writable.
add_storing_todo() {
    local file=${hfiles[$1]} cmd
    if [ "$file" = "$HOME/.gitconfig" ]; then
        cmd="git config --global"
    else
        cmd="git config --file $(printf '%q' "$file")"
        [ -w "$file" ] || cmd="sudo $cmd"
    fi
    cmd="$cmd --fixed-value --unset-all $(printf '%q' "${hkeys[$1]}") $(printf '%q' "${hvals[$1]}")"
    add_todo "Remove the storing helper ${hvals[$1]} from $(disp "$file"): it records the tokens this helper hands out and can hand them to other repositories:" "$cmd"
}

echo
if [ "${#hosts[@]}" -gt 0 ]; then
    echo "Credential helpers per host, from system and global config, in the order git runs them:"
    urls=()
    for h in "${hosts[@]}"; do urls+=("https://$h"); done
    width "${urls[@]}"
    for h in "${hosts[@]}"; do
        u=https://$h
        helpers_for "$u"
        n_ours=0 before= ctx=()
        for i in "${!hvals[@]}"; do
            from="$(disp "${hfiles[$i]}") (${hkeys[$i]})"
            case $(helper_kind "${hvals[$i]}") in
                ours) n_ours=$((n_ours + 1)); ctx+=("|runs ${hvals[$i]}, from $from") ;;
                storing) ctx+=("FAIL|runs storing helper ${hvals[$i]}, from $from"); add_storing_todo "$i" ;;
                other) [ "$n_ours" -gt 0 ] || before="$before ${hvals[$i]}"; ctx+=("|runs ${hvals[$i]}, from $from") ;;
            esac
        done
        if [ "$n_ours" -eq 0 ]; then
            line FAIL "$u" "$NAME not registered"
            key="credential.https://$h.helper"
            mapfile -t cur < <(git config --global --get-all "$key" 2>/dev/null)
            case ${#cur[@]} in
                0) add_todo "Register the helper for $h:" "git config --global $key $NAME" ;;
                1) add_todo "Register the helper for $h (replaces ${cur[0]} under the same key):" "git config --global $key $NAME" ;;
                *) add_todo "Register the helper for $h (adds it to the ${#cur[@]} helpers under the same key):" "git config --global --add $key $NAME" ;;
            esac
        else
            line ok "$u" "$NAME registered"
            [ "$n_ours" -eq 1 ] ||
                line warn "$u" "$NAME is registered $n_ours times; remove the duplicates"
            [ -z "$before" ] ||
                line warn "$u" "$NAME runs after:$before; an answer from those wins"
        fi
        for c in "${ctx[@]}"; do line "${c%%|*}" "$u" "${c#*|}"; done
    done
else
    echo "Credential helpers, from system and global config:"
    helpers_for ""
    n_storing=0
    for i in "${!hvals[@]}"; do
        [ "$(helper_kind "${hvals[$i]}")" = storing ] || continue
        n_storing=$((n_storing + 1))
        line FAIL helpers "a storing helper applies to every host: ${hvals[$i]}, from $(disp "${hfiles[$i]}") (${hkeys[$i]})"
        add_storing_todo "$i"
    done
    [ "$n_storing" -gt 0 ] || line ok helpers "no storing helper applies to every host"
    registered=$(git config --global --get-regexp '^credential\..+\.helper$' 2>/dev/null |
                 awk -v n="$NAME" '$2 == n { k = $1; sub(/^credential\./, "", k); sub(/\.helper$/, "", k); print k }')
    if [ -n "$registered" ]; then
        while read -r u; do line ok registered "$NAME for $u, in ~/.gitconfig"; done <<< "$registered"
    else
        line "" registered "$NAME for no host in ~/.gitconfig; name your hosts to check them: $install_cmd --check github.com"
    fi
fi

# --- agent rules -------------------------------------------------------------
echo
echo "Agent rules:"
case "$SHARE" in
    "$HOME"/*) import="@~/${SHARE#"$HOME"/}/$RULES" ;;
    *) import="@$SHARE/$RULES" ;;
esac
W=19
if grep -qsF "@$SHARE/$RULES" "$HOME/.claude/CLAUDE.md" ||
   grep -qsF "$import" "$HOME/.claude/CLAUDE.md"; then
    line ok "~/.claude/CLAUDE.md" "imports them"
else
    line warn "~/.claude/CLAUDE.md" "does not import them, see Optional"
    add_optional "Load the agent rules into every Claude Code session: add this line to ~/.claude/CLAUDE.md" \
        "$import" \
        "Other agents: point them at $SHARE/$RULES"$'\n'"The rules tell agents to run 'git $NAME check' when git authentication fails."
fi

# --- optional, per repository, to do -----------------------------------------
if [ "${#optional[@]}" -gt 0 ]; then
    echo
    echo "Optional:"
    for i in "${!optional[@]}"; do
        echo
        echo "  ${optional[$i]}"
        echo
        print_cmds "${optional_cmds[$i]}"
        [ -z "${optional_notes[$i]}" ] || { echo; while IFS= read -r t; do echo "    $t"; done <<< "${optional_notes[$i]}"; }
    done
fi

echo
echo "Then, per repository: name its entry (nothing is derived), then check:"
echo
print_cmds "git config credential.https://<host>.passEntry <entry>"$'\n'"git $NAME check"

print_todo
exit "$status"
