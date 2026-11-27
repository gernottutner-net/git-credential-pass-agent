#!/usr/bin/env bash
# Copyright (C) 2026 Gernot Tutner
# SPDX-License-Identifier: GPL-3.0-or-later
# Offline test suite: fake stores, a stub `pass`, local HTTP servers.
# Usage: tests/run.sh [substring of a test name]
#
# Needs bash, git and, for the cases with real git traffic, python3.
# Never touches the real password store: see tests/lib.sh.

set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# --- cases from the handoff table ---------------------------------------

t01_two_repos_same_host_each_get_their_own() {
    new_repo "$T/a" tok/a
    new_repo "$T/b" tok/b
    fill "$T/a" https github.com; assert_has "$OUT" "password=FAKE:good:tok/a"
    fill "$T/b" https github.com; assert_has "$OUT" "password=FAKE:good:tok/b"
}

t02_path_is_ignored() {
    git config --global credential.useHttpPath true
    new_repo "$T/a" tok/a
    fill "$T/a" https github.com path=org/other.git
    assert_has "$OUT" "password=FAKE:good:tok/a"
}

t03_outside_any_repository() {
    mkdir "$T/outside"
    helper "$T/outside" https github.com
    assert_eq "$RC" 0
    assert_eq "$OUT" ""
    assert_has "$ERR" "no credential.passEntry for https://github.com."
}

t04_scoped_entry_other_host_gets_nothing() {
    new_repo "$T/a"
    git -C "$T/a" config credential.https://github.com.passEntry tok/a
    fill "$T/a" https gitlab.example.com
    assert_lacks "$OUT" "FAKE:" "credential fill, other host"
    fill "$T/a" https github.com
    assert_has "$OUT" "password=FAKE:good:tok/a"

    need_python
    start_server one; start_server two
    git config --global "credential.http://127.0.0.1:$PORT_one.helper" pass-agent
    git config --global "credential.http://127.0.0.1:$PORT_two.helper" pass-agent
    git -C "$T/a" config "credential.http://127.0.0.1:$PORT_one.passEntry" tok/a
    git -C "$T/a" ls-remote "http://127.0.0.1:$PORT_two/r.git" >/dev/null 2>&1
    assert_eq "$(cat "$T/two.log")" "" "ls-remote, other host"
    git -C "$T/a" ls-remote "http://127.0.0.1:$PORT_one/r.git" >/dev/null 2>&1
    assert_has "$(cat "$T/one.log")" "x-access-token:FAKE:good:tok/a" "ls-remote, own host"
}

t05_redirect_to_other_registered_host() {
    need_python
    start_server two
    start_server one --redirect "http://127.0.0.1:$PORT_two"
    git config --global "credential.http://127.0.0.1:$PORT_one.helper" pass-agent
    git config --global "credential.http://127.0.0.1:$PORT_two.helper" pass-agent

    new_repo "$T/scoped"
    git -C "$T/scoped" config "credential.http://127.0.0.1:$PORT_one.passEntry" tok/a
    git -C "$T/scoped" ls-remote "http://127.0.0.1:$PORT_one/r.git" >/dev/null 2>&1
    assert_eq "$(cat "$T/two.log")" "" "scoped entry"

    # The documented limit: an unscoped entry follows the redirect ...
    new_repo "$T/plain" tok/b
    git -C "$T/plain" ls-remote "http://127.0.0.1:$PORT_one/r.git" >/dev/null 2>&1
    assert_has "$(cat "$T/two.log")" "FAKE:good:tok/b" "unscoped entry"
    # ... unless redirects are not followed.
    : > "$T/two.log"
    git -C "$T/plain" -c http.followRedirects=false \
        ls-remote "http://127.0.0.1:$PORT_one/r.git" >/dev/null 2>&1
    assert_eq "$(cat "$T/two.log")" "" "followRedirects=false"
}

t06_unscoped_entry_other_host_gets_token_documented_limit() {
    new_repo "$T/a" tok/a
    fill "$T/a" https gitlab.example.com
    assert_has "$OUT" "password=FAKE:good:tok/a"

    need_python
    start_server two
    git config --global "credential.http://127.0.0.1:$PORT_two.helper" pass-agent
    git -C "$T/a" ls-remote "http://127.0.0.1:$PORT_two/r.git" >/dev/null 2>&1
    assert_has "$(cat "$T/two.log")" "FAKE:good:tok/a"
}

t07_locked_key() {
    new_repo "$T/a" tok/a
    LOCKED=1 helper "$T/a" https github.com
    assert_eq "$RC" 0
    assert_eq "$OUT" ""
    assert_has "$ERR" "entry tok/a exists in $HOME/.password-store/good but did not decrypt"
    assert_has "$ERR" "  gpg: decryption failed: No secret key"
}

t08_entry_missing() {
    new_repo "$T/a" tok/zzz
    helper "$T/a" https github.com
    assert_eq "$RC" 0
    assert_eq "$OUT" ""
    assert_has "$ERR" "no entry tok/zzz in $HOME/.password-store/good."
    assert_lacks "$ERR" ".gpg-id"
    [ ! -e "$PASS_LOG" ] || fail "pass was called for a missing entry"
}

t09_store_and_erase_do_nothing() {
    new_repo "$T/a" tok/a
    local before after op
    before=$(cd "$HOME/.password-store" && find . -exec ls -ld --time-style=+%s.%N {} +)
    for op in store erase; do
        OUT=$(cd "$T/a" && printf 'protocol=https\nhost=github.com\nusername=u\npassword=p\n\n' |
              git-credential-pass-agent "$op" 2>&1)
        RC=$?
        assert_eq "$RC" 0 "$op"
        assert_eq "$OUT" "" "$op"
    done
    after=$(cd "$HOME/.password-store" && find . -exec ls -ld --time-style=+%s.%N {} +)
    assert_eq "$after" "$before" "store changed"
    [ ! -e "$PASS_LOG" ] || fail "pass was called"
}

t10_clone_with_entry_on_command_line() {
    need_python
    mkdir "$T/www"
    serve_repo "$T/www/r.git"
    start_server one --serve "$T/www"
    git config --global "credential.http://127.0.0.1:$PORT_one.helper" pass-agent
    (cd "$T" && git clone -q -c credential.passEntry=tok/a \
        "http://127.0.0.1:$PORT_one/r.git" clone) 2>"$T/err" || fail "clone failed: $(cat "$T/err")"
    assert_has "$(cat "$T/one.log")" "x-access-token:FAKE:good:tok/a"
    assert_eq "$(git -C "$T/clone" config credential.passEntry)" tok/a "entry kept"
}

t11_wrong_password_store_dir_is_ignored() {
    new_repo "$T/a" tok/a
    fill "$T/a" https github.com
    assert_has "$OUT" "password=FAKE:good:tok/a"
    assert_lacks "$OUT" "wrong-store"
}

t12_entry_starting_with_dash_is_a_name() {
    new_repo "$T/a" -dash
    helper "$T/a" https github.com
    assert_has "$OUT" "password=FAKE:good:-dash"
}

t13_gpg_warning_does_not_reach_the_token() {
    new_repo "$T/a" tok/a
    GPG_WARN=1 helper "$T/a" https github.com
    assert_eq "$OUT" "$(printf 'username=x-access-token\npassword=FAKE:good:tok/a')"
}

# --- further cases ------------------------------------------------------

t14_git_ignores_a_helpers_exit_code() {
    new_repo "$T/a" tok/a
    git config --global credential.https://exit.example.com.helper '!f() { cat >/dev/null; exit 3; }; f'
    git config --global --add credential.https://exit.example.com.helper pass-agent
    fill "$T/a" https exit.example.com
    assert_eq "$RC" 0
    assert_has "$OUT" "password=FAKE:good:tok/a"
}

t15_only_the_first_line_is_used() {
    new_repo "$T/a" tok/a
    helper "$T/a" https github.com
    assert_lacks "$OUT" "metadata-line"
}

t16_default_store_is_password_store() {
    git config --global --unset credential.passStore
    new_repo "$T/a" good/tok/a
    helper "$T/a" https github.com
    assert_has "$OUT" "password=FAKE:.password-store:good/tok/a"
    git -C "$T/a" config credential.passEntry tok/a
    helper "$T/a" https github.com
    assert_eq "$OUT" ""
    assert_has "$ERR" "no entry tok/a in $HOME/.password-store."
    assert_has "$ERR" "has no .gpg-id: is credential.passStore the store's root?"
}

t17_store_does_not_exist() {
    git config --global credential.passStore '~/nope'
    new_repo "$T/a" tok/a
    helper "$T/a" https github.com
    assert_eq "$OUT" ""
    assert_has "$ERR" "store $HOME/nope does not exist."
}

t18_empty_first_line() {
    new_repo "$T/a" tok/a
    EMPTY_FIRST=1 helper "$T/a" https github.com
    assert_eq "$OUT" ""
    assert_has "$ERR" "its first line is empty"
}

t19_username() {
    new_repo "$T/a" tok/a
    git -C "$T/a" config credential.https://gitlab.example.com.passUser oauth2
    helper "$T/a" https github.com;         assert_has "$OUT" "username=x-access-token"
    helper "$T/a" https gitlab.example.com; assert_has "$OUT" "username=oauth2"
    helper "$T/a" https github.com username=alice
    assert_has "$OUT" "username=alice" "username from the request wins"
}

t20_version() {
    local v
    v=$(sed -n 's/^VERSION=//p' "$ROOT/git-credential-pass-agent")
    assert_eq "$(git-credential-pass-agent --version)" "git-credential-pass-agent $v"
}

t21_scoped_entry_wins_over_plain() {
    new_repo "$T/a" tok/b
    git -C "$T/a" config credential.https://github.com.passEntry tok/a
    helper "$T/a" https github.com;         assert_has "$OUT" "password=FAKE:good:tok/a"
    helper "$T/a" https gitlab.example.com; assert_has "$OUT" "password=FAKE:good:tok/b"
}

# --- runner -------------------------------------------------------------

filter=${1:-}
passed=0 failed=0 skipped=0
log=$(mktemp)
for t in $(declare -F | awk '$3 ~ /^t[0-9]/ {print $3}'); do
    [ -z "$filter" ] || [[ $t == *"$filter"* ]] || continue
    ( setup; "$t" ) >"$log" 2>&1
    case $? in
        0)  passed=$((passed + 1)); echo "ok    $t" ;;
        77) skipped=$((skipped + 1)); echo "skip  $t"; grep '^    skipped:' "$log" ;;
        *)  failed=$((failed + 1)); echo "FAIL  $t"; sed 's/^/      /' "$log" ;;
    esac
done
rm -f "$log"
echo "passed $passed, failed $failed, skipped $skipped"
[ "$failed" -eq 0 ]
