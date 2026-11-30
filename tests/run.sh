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
    git config --global "credential.http://127.0.0.1:$PORT_one.helper" gtn-pass-agent
    git config --global "credential.http://127.0.0.1:$PORT_two.helper" gtn-pass-agent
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
    git config --global "credential.http://127.0.0.1:$PORT_one.helper" gtn-pass-agent
    git config --global "credential.http://127.0.0.1:$PORT_two.helper" gtn-pass-agent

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
    git config --global "credential.http://127.0.0.1:$PORT_two.helper" gtn-pass-agent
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
              git-credential-gtn-pass-agent "$op" 2>&1)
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
    git config --global "credential.http://127.0.0.1:$PORT_one.helper" gtn-pass-agent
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
    git config --global --add credential.https://exit.example.com.helper gtn-pass-agent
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
    v=$(sed -n 's/^VERSION=//p' "$ROOT/git-credential-gtn-pass-agent")
    assert_eq "$(git-credential-gtn-pass-agent --version)" "git-credential-gtn-pass-agent $v"
}

t21_scoped_entry_wins_over_plain() {
    new_repo "$T/a" tok/b
    git -C "$T/a" config credential.https://github.com.passEntry tok/a
    helper "$T/a" https github.com;         assert_has "$OUT" "password=FAKE:good:tok/a"
    helper "$T/a" https gitlab.example.com; assert_has "$OUT" "password=FAKE:good:tok/b"
}

t22_storing_helper_before_it_hands_over_another_repos_token() {
    new_repo "$T/a" tok/a
    new_repo "$T/b" tok/b
    git config --global credential.helper store
    git config --global --add credential.helper gtn-pass-agent
    printf 'protocol=https\nhost=github.com\nusername=x-access-token\npassword=FAKE:good:tok/a\n\n' |
        git -C "$T/a" credential approve
    fill "$T/b" https github.com
    assert_has "$OUT" "password=FAKE:good:tok/a" "B gets A's token"
    # With useHttpPath the stored credential is filed under A's path.
    git config --global credential.useHttpPath true
    rm -f "$HOME/.git-credentials"
    printf 'protocol=https\nhost=github.com\npath=org/a.git\nusername=x-access-token\npassword=FAKE:good:tok/a\n\n' |
        git -C "$T/a" credential approve
    fill "$T/b" https github.com path=org/b.git
    assert_has "$OUT" "password=FAKE:good:tok/b" "useHttpPath"
}

t23_clone_inside_a_repository_gets_no_token() {
    need_python
    mkdir "$T/www"
    serve_repo "$T/www/r.git"
    start_server one --serve "$T/www"
    git config --global "credential.http://127.0.0.1:$PORT_one.helper" gtn-pass-agent
    new_repo "$T/a" tok/a
    (cd "$T/a" && git clone -q "http://127.0.0.1:$PORT_one/r.git" inner) >/dev/null 2>&1
    assert_eq "$(cat "$T/one.log")" "" "token sent"
}

t24_git_calls_store_after_a_successful_authentication() {
    need_python
    mkdir "$T/www"
    serve_repo "$T/www/r.git"
    start_server one --serve "$T/www"
    local u="http://127.0.0.1:$PORT_one"
    git config --global "credential.$u.helper" "!f() { echo \"\$1\" >> \"$T/ops\"; cat >/dev/null; }; f"
    git config --global --add "credential.$u.helper" gtn-pass-agent
    new_repo "$T/a" tok/a
    git -C "$T/a" ls-remote "$u/r.git" >/dev/null 2>&1 || fail "ls-remote failed"
    assert_eq "$(tr '\n' ' ' < "$T/ops")" "get store "
}

t25_git_runs_the_first_helper_of_that_name() {
    # A registered name is looked up as git-credential-<name>: git's exec path
    # first, then PATH in order. Extra words in the value are passed on.
    local d req='protocol=https\nhost=example.com\nusername=x\n\n'
    for d in p1 p2 exec; do
        mkdir -p "$T/$d"
        printf '#!/bin/sh\necho "password=FAKE-%s $*"\n' "$d" > "$T/$d/git-credential-demo"
        chmod +x "$T/$d/git-credential-demo"
    done
    OUT=$(printf "$req" | PATH="$T/p1:$T/p2:$PATH" git -c credential.helper=demo credential fill)
    assert_has "$OUT" "password=FAKE-p1 get" "p1 first"
    OUT=$(printf "$req" | PATH="$T/p2:$T/p1:$PATH" git -c credential.helper=demo credential fill)
    assert_has "$OUT" "password=FAKE-p2 get" "p2 first"
    OUT=$(printf "$req" | PATH="$T/p1:$PATH" git -c 'credential.helper=demo --opt x' credential fill)
    assert_has "$OUT" "password=FAKE-p1 --opt x get" "extra words"
    OUT=$(printf "$req" | GIT_EXEC_PATH="$T/exec" PATH="$T/p1:$PATH" git -c credential.helper=demo credential fill)
    assert_has "$OUT" "password=FAKE-exec get" "exec path before PATH"
}

# --- git gtn-pass-agent check -----------------------------------------------

# run_check DIR [ARG...]: sets OUT (stdout and stderr) and RC.
run_check() {
    local dir=$1; shift
    OUT=$(cd "$dir" && git gtn-pass-agent check "$@" 2>&1)
    RC=$?
}

# assert_line STATUS LABEL TEXT: OUT has a line with that status and label
# that contains TEXT.
assert_line() {
    printf '%s\n' "$OUT" | grep -E "^$1 +$2 " | grep -qF -- "$3" ||
        fail "no line [$1 $2 ...$3...] in:"$'\n'"$OUT"
}

# smart_clone [SERVER_ARG...]: a served repository, cloned to $T/a with an
# entry bound to the server's URL. Sets URL.
smart_clone() {
    need_python
    mkdir "$T/www"
    serve_repo "$T/www/r.git"
    start_server one --serve "$T/www" "$@"
    URL="http://127.0.0.1:$PORT_one"
    git config --global "credential.$URL.helper" gtn-pass-agent
    (cd "$T" && git clone -q -c "credential.$URL.passEntry=tok/a" "$URL/r.git" a) 2>"$T/err" ||
        fail "clone failed: $(cat "$T/err")"
}

# github_repo: $T/a with an https://github.com remote and one commit.
github_repo() {
    new_repo "$T/a"
    git -C "$T/a" commit -q --allow-empty -m init
    git -C "$T/a" remote add origin https://github.com/org/repo.git
}

t30_check_all_ok() {
    smart_clone
    run_check "$T/a"
    assert_eq "$RC" 0 "$OUT"
    assert_line ok helper "$HOME/.local/bin/git-credential-gtn-pass-agent"
    assert_line warn remote "plain HTTP"
    assert_line ok registered "credential.$URL.helper"
    assert_line ok helpers "no storing helper applies"
    assert_line ok store "$HOME/.password-store/good (credential.passStore)"
    assert_line ok entry "tok/a, bound to $URL"
    assert_line ok decrypts "username x-access-token, token 15 characters"
    assert_line ok push "dry-run push to main accepted"
    assert_lacks "$OUT" "FAKE:"
}

t31_check_unscoped_entry_warns() {
    smart_clone
    git -C "$T/a" config --unset "credential.$URL.passEntry"
    git -C "$T/a" config credential.passEntry tok/a
    run_check "$T/a"
    assert_eq "$RC" 0 "$OUT"
    assert_line warn entry "tok/a is bound to no host"
    assert_has "$OUT" "fix: git config --unset credential.passEntry && git config credential.$URL.passEntry tok/a"
    assert_line ok push "accepted"
}

t32_check_read_only_token() {
    smart_clone --read-only
    run_check "$T/a"
    assert_eq "$RC" 0 "$OUT"
    assert_line warn push "read-only token or no push permission"
}

t33_check_ssh_remote() {
    new_repo "$T/a"
    git -C "$T/a" remote add origin git@github.com:org/repo.git
    run_check "$T/a"
    assert_eq "$RC" 0 "$OUT"
    assert_line -- remote "not HTTP(S), so the helper is not involved"
}

t34_check_storing_helper() {
    github_repo
    git -C "$T/a" config credential.https://github.com.passEntry tok/a
    git config --global --add credential.helper store
    run_check "$T/a" --offline
    assert_eq "$RC" 1 "$OUT"
    assert_line FAIL helpers "storing helper 'store' applies"
    assert_line -- push "skipped"
}

t35_check_locked_key() {
    github_repo
    git -C "$T/a" config credential.https://github.com.passEntry tok/a
    OUT=$(cd "$T/a" && LOCKED=1 git gtn-pass-agent check --offline 2>&1); RC=$?
    assert_eq "$RC" 1 "$OUT"
    assert_line FAIL decrypts "the helper returned no token"
    assert_has "$OUT" "exists in $HOME/.password-store/good but did not decrypt"
    assert_has "$OUT" "gpg: decryption failed"
}

t36_check_entry_missing() {
    github_repo
    git -C "$T/a" config credential.https://github.com.passEntry tok/zzz
    run_check "$T/a" --offline
    assert_eq "$RC" 1 "$OUT"
    assert_line FAIL entry "no entry tok/zzz in $HOME/.password-store/good"
    assert_line -- decrypts "skipped"
}

t37_check_no_entry_and_not_registered() {
    new_repo "$T/a"
    git -C "$T/a" remote add origin https://code.example.org/org/repo.git
    run_check "$T/a" --offline
    assert_eq "$RC" 1 "$OUT"
    assert_line FAIL registered "no credential helper gtn-pass-agent applies to https://code.example.org"
    assert_has "$OUT" "fix: git config --global credential.https://code.example.org.helper gtn-pass-agent"
    assert_line FAIL entry "no credential.passEntry for https://code.example.org"
}

t38_check_duplicate_registration() {
    github_repo
    git -C "$T/a" config credential.https://github.com.passEntry tok/a
    git -C "$T/a" config credential.https://github.com.helper gtn-pass-agent
    run_check "$T/a" --offline
    assert_eq "$RC" 0 "$OUT"
    assert_line warn registered "registered 2 times"
}

t39_check_outside_repository() {
    mkdir "$T/outside"
    run_check "$T/outside"
    assert_eq "$RC" 1 "$OUT"
    assert_line FAIL repository "not inside a git repository"
}

t40_check_no_commits() {
    new_repo "$T/a"
    git -C "$T/a" remote add origin https://github.com/org/repo.git
    git -C "$T/a" config credential.https://github.com.passEntry tok/a
    run_check "$T/a"
    assert_eq "$RC" 0 "$OUT"
    assert_line -- push "no commits"
}

t41_check_other_helper_first_on_path() {
    github_repo
    git -C "$T/a" config credential.https://github.com.passEntry tok/a
    ln -s "$ROOT/git-credential-gtn-pass-agent" "$T/bin/git-credential-gtn-pass-agent"
    run_check "$T/a" --offline
    assert_eq "$RC" 1 "$OUT"
    assert_line FAIL helper "git runs $T/bin/git-credential-gtn-pass-agent"
}

t42_check_password_in_remote_url_is_not_shown() {
    new_repo "$T/a"
    git -C "$T/a" commit -q --allow-empty -m init
    git -C "$T/a" remote add origin https://u:s3cr3t-in-url@github.com/org/repo.git
    git -C "$T/a" config credential.https://github.com.passEntry tok/a
    run_check "$T/a"
    assert_eq "$RC" 1 "$OUT"
    assert_line FAIL remote "URL contains a password"
    assert_lacks "$OUT" "s3cr3t-in-url"
    assert_line -- push "skipped"
}

t43_check_version() {
    local v
    v=$(sed -n 's/^VERSION=//p' "$ROOT/git-gtn-pass-agent")
    assert_eq "$(git gtn-pass-agent --version)" "git-gtn-pass-agent $v"
}

# --- install.sh -----------------------------------------------------------

# fresh_install [ARG...]: remove the test symlinks, run install.sh. Sets OUT, RC.
fresh_install() {
    rm -f "$HOME/.local/bin/"git-*
    OUT=$("$ROOT/install.sh" "$@" 2>&1); RC=$?
}
# assert_row TEXT / lacks_row TEXT: a report line in OUT, matched with runs of
# spaces squeezed, so without the column padding: "ok git 2.34.1 (...)".
assert_row() { assert_has "$(printf '%s' "$OUT" | tr -s ' ')" "$1"; }
lacks_row() { assert_lacks "$(printf '%s' "$OUT" | tr -s ' ')" "$1"; }
# todo_cmds: the commands under "To do" in OUT, one per line, as printed.
todo_cmds() { printf '%s\n' "$OUT" | sed -n '/^To do, in this order:/,$s/^      //p'; }
# run_todo: run every command under "To do" but the last, which checks again,
# in plain bash.
run_todo() { todo_cmds | head -n -1 | bash || fail "printed commands failed: $(todo_cmds)"; }
vers() { v=$(sed -n 's/^VERSION=//p' "$ROOT/git-gtn-pass-agent"); r=$(sed -n 's/^Version: //p' "$ROOT/AGENT-RULES.md"); }

t50_install_copies_and_check_is_in_sync() {
    local f v r
    vers
    fresh_install github.com
    assert_eq "$RC" 0 "$OUT"
    for f in git-credential-gtn-pass-agent git-gtn-pass-agent; do
        [ -f "$HOME/.local/bin/$f" ] && [ ! -L "$HOME/.local/bin/$f" ] || fail "$f not copied"
        assert_eq "$(stat -c %a "$HOME/.local/bin/$f")" 755 "$f mode"
    done
    assert_eq "$(stat -c %a "$HOME/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md")" 644
    assert_row "ok ~/.local/bin/git-credential-gtn-pass-agent installed ($v)"
    assert_row "ok https://github.com gtn-pass-agent registered"
    assert_has "$OUT" "Nothing to do."
    OUT=$("$ROOT/install.sh" --check 2>&1); RC=$?
    assert_eq "$RC" 0 "$OUT"
    assert_row "ok ~/.local/bin/git-gtn-pass-agent same as this checkout ($v)"
    assert_row "ok ~/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md same as this checkout (rules version $r)"
    assert_lacks "$OUT" "To do"
}

t51_check_before_install_and_after_a_change() {
    local v r
    vers
    rm -f "$HOME/.local/bin/"git-*
    OUT=$("$ROOT/install.sh" --check 2>&1); RC=$?
    assert_eq "$RC" 1
    assert_row "FAIL ~/.local/bin/git-credential-gtn-pass-agent not installed"
    assert_has "$OUT" "1. Install the files; its report should end with \"Nothing to do\":"
    assert_eq "$(todo_cmds)" "./install.sh"
    [ ! -e "$HOME/.local/bin/git-credential-gtn-pass-agent" ] || fail "--check copied a file"
    fresh_install
    echo "# edited in place" >> "$HOME/.local/bin/git-gtn-pass-agent"
    OUT=$("$ROOT/install.sh" --check 2>&1); RC=$?
    assert_eq "$RC" 1
    assert_row "FAIL ~/.local/bin/git-gtn-pass-agent older or edited: $v installed, $v here"
    assert_has "$OUT" "1. Update the installed files (replaces edited copies; keep your changes first); its report should end with \"Nothing to do\":"
}

t52_install_never_edits_gitconfig_and_prints_missing_registrations() {
    local before
    git config --global --unset credential.https://gitlab.example.com.helper
    before=$(sha256sum < "$HOME/.gitconfig")
    fresh_install github.com gitlab.example.com
    assert_eq "$(sha256sum < "$HOME/.gitconfig")" "$before" ".gitconfig changed"
    assert_eq "$RC" 1
    assert_row "FAIL https://gitlab.example.com gtn-pass-agent not registered"
    assert_has "$OUT" "1. Register the helper for gitlab.example.com:"
    assert_eq "$(todo_cmds)" "git config --global credential.https://gitlab.example.com.helper gtn-pass-agent
./install.sh --check github.com gitlab.example.com"
    # The printed commands, run in plain bash, leave nothing to do.
    run_todo
    OUT=$("$ROOT/install.sh" --check github.com gitlab.example.com 2>&1); RC=$?
    assert_eq "$RC" 0 "$OUT"
    assert_row "ok https://gitlab.example.com gtn-pass-agent registered"
    assert_has "$OUT" "Nothing to do."
}

t53_install_warns_about_an_unpinned_store() {
    git config --global --unset credential.passStore
    fresh_install
    assert_eq "$RC" 0 "$OUT"
    assert_row "warn store ~/.password-store (default; credential.passStore is not set) has no .gpg-id, see Optional"
    assert_has "$OUT" "      git config --global credential.passStore <path of the store>"
    assert_has "$OUT" "Nothing to do."
}

t54_install_reports_path_and_storing_helper() {
    ln -s "$ROOT/git-gtn-pass-agent" "$T/bin/git-gtn-pass-agent"
    git config --global --add credential.helper cache
    fresh_install
    assert_eq "$RC" 1
    assert_row "FAIL PATH git-gtn-pass-agent resolves to $T/bin/git-gtn-pass-agent, not ~/.local/bin/git-gtn-pass-agent"
    assert_has "$OUT" "Put $HOME/.local/bin before $T/bin on PATH, in your shell's startup file."
    assert_row "FAIL helpers a storing helper applies to every host: cache, from ~/.gitconfig (credential.helper)"
    assert_has "$(todo_cmds)" "git config --global --fixed-value --unset-all credential.helper cache"
    assert_row "ok pass 1.7.4 (≥ 1.7 tested)"
    todo_cmds | grep -- --unset-all | bash || fail "printed removal failed"
    assert_eq "$(git config --global --get-all credential.helper)" "" "storing helper left"
}

t55_install_reports_the_rules_import() {
    fresh_install
    assert_row "warn ~/.claude/CLAUDE.md does not import them, see Optional"
    assert_has "$OUT" "      @~/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md"
    mkdir -p "$HOME/.claude"
    echo "@~/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md" > "$HOME/.claude/CLAUDE.md"
    fresh_install
    assert_row "ok ~/.claude/CLAUDE.md imports them"
    assert_lacks "$OUT" "@~/.local/share"
}

t56_install_replaces_an_earlier_copy_and_reports_versions() {
    local v r
    vers
    fresh_install
    sed -i 's/^VERSION=.*/VERSION=0.0.0-old/' "$HOME/.local/bin/git-gtn-pass-agent"
    OUT=$("$ROOT/install.sh" 2>&1); RC=$?
    assert_row "ok ~/.local/bin/git-gtn-pass-agent replaced (0.0.0-old -> $v)"
    assert_row "ok ~/.local/bin/git-credential-gtn-pass-agent unchanged ($v)"
    cmp -s "$ROOT/git-gtn-pass-agent" "$HOME/.local/bin/git-gtn-pass-agent" || fail "earlier copy not replaced"
    sed -i 's/^Version: .*/Version: 0/' "$HOME/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md"
    OUT=$("$ROOT/install.sh" --check 2>&1)
    assert_row "FAIL ~/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md older or edited: rules version 0 installed, rules version $r here"
    OUT=$("$ROOT/install.sh" 2>&1)
    assert_row "ok ~/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md replaced (rules version 0 -> rules version $r)"
    [ ! -e "$HOME/.local/bin/git-gtn-pass-agent.bak" ] || fail "a backup was left"
}

t57_install_refuses_a_foreign_file_and_installs_nothing() {
    rm -f "$HOME/.local/bin/"git-*
    printf '#!/bin/sh\necho someone else\n' > "$HOME/.local/bin/git-gtn-pass-agent"
    OUT=$("$ROOT/install.sh" 2>&1); RC=$?
    assert_eq "$RC" 1
    assert_has "$OUT" "Nothing installed"
    assert_row "FAIL ~/.local/bin/git-gtn-pass-agent in the way: not from this project"
    assert_has "$OUT" "~/.local/bin/git-gtn-pass-agent: not from this project"
    assert_has "$OUT" "2. Then install; its report should end with \"Nothing to do\":"
    assert_eq "$(cat "$HOME/.local/bin/git-gtn-pass-agent")" "#!/bin/sh
echo someone else" "foreign file changed"
    [ ! -e "$HOME/.local/bin/git-credential-gtn-pass-agent" ] || fail "helper installed beside a refusal"
    [ ! -e "$HOME/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md" ] || fail "rules installed beside a refusal"
    OUT=$("$ROOT/install.sh" --check 2>&1); RC=$?
    assert_eq "$RC" 1
    assert_row "FAIL ~/.local/bin/git-gtn-pass-agent in the way: not from this project"
}

t58_install_refuses_a_symlink_and_a_directory() {
    # setup leaves symlinks into the checkout in ~/.local/bin
    mkdir -p "$HOME/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md"
    OUT=$("$ROOT/install.sh" 2>&1); RC=$?
    assert_eq "$RC" 1
    assert_row "FAIL ~/.local/bin/git-credential-gtn-pass-agent in the way: a symlink to $ROOT/git-credential-gtn-pass-agent"
    assert_row "FAIL ~/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md in the way: a directory"
    [ -L "$HOME/.local/bin/git-gtn-pass-agent" ] || fail "symlink replaced"
    [ -z "$(ls -A "$HOME/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md")" ] || fail "copied into the directory"
}

t59_install_with_name_and_prefix() {
    local o=$T/opt v r
    vers
    fresh_install --name gcp --prefix "$o" github.com
    cmp -s "$ROOT/git-credential-gtn-pass-agent" "$o/bin/git-credential-gcp" || fail "helper not copied unchanged"
    cmp -s "$ROOT/git-gtn-pass-agent" "$o/bin/git-gcp" || fail "command not copied unchanged"
    sed 's/gtn-pass-agent/gcp/g' "$ROOT/AGENT-RULES.md" | cmp -s - "$o/share/git-credential-gcp/AGENT-RULES.md" ||
        fail "rules: not the checkout with the name filled in"
    assert_has "$(cat "$o/share/git-credential-gcp/AGENT-RULES.md")" "run \`git gcp check\`"
    [ -z "$(ls -A "$HOME/.local/bin")" ] || fail "something installed into ~/.local/bin"
    assert_row "ok $o/bin/git-gcp installed ($v)"
    assert_row "FAIL PATH git-credential-gcp is not on PATH"
    assert_has "$OUT" "Add $o/bin to PATH, in your shell's startup file."
    assert_has "$(todo_cmds)" "git config --global credential.https://github.com.helper gcp"
    assert_has "$(todo_cmds)" "./install.sh --check --name gcp --prefix $o github.com"
    assert_has "$OUT" "      @$o/share/git-credential-gcp/AGENT-RULES.md"
    assert_has "$OUT" "The rules tell agents to run 'git gcp check'"
    assert_has "$OUT" "      git gcp check"
    OUT=$("$ROOT/install.sh" --check --name gcp --prefix "$o/" 2>&1)
    assert_row "ok $o/bin/git-gcp same as this checkout ($v)"
    assert_row "ok $o/share/git-credential-gcp/AGENT-RULES.md same as this checkout (rules version $r)"
}

t60_renamed_install_runs_and_checks() {
    local v
    v=$(sed -n 's/^VERSION=//p' "$ROOT/git-gtn-pass-agent")
    fresh_install --name gcp --prefix "$T/opt"
    export PATH="$T/opt/bin:$PATH"
    git config --global --unset credential.https://github.com.helper
    git config --global credential.https://github.com.helper gcp
    github_repo
    git -C "$T/a" config credential.https://github.com.passEntry tok/a
    fill "$T/a" https github.com
    assert_has "$OUT" "password=FAKE:good:tok/a"
    assert_eq "$(git credential-gcp --version)" "git-credential-gcp $v"
    assert_eq "$(git gcp --version)" "git-gcp $v"
    OUT=$(cd "$T/a" && git gcp check --offline 2>&1); RC=$?
    assert_eq "$RC" 0 "$OUT"
    assert_line ok helper "$T/opt/bin/git-credential-gcp ($v)"
    assert_line ok registered "credential.https://github.com.helper"
    assert_line ok decrypts "token 15 characters"
    git config --global --unset credential.https://github.com.helper
    OUT=$(cd "$T/a" && git gcp check --offline 2>&1)
    assert_line FAIL registered "no credential helper gcp applies to https://github.com"
    assert_has "$OUT" "fix: git config --global credential.https://github.com.helper gcp"
}

t61_rerun_without_options_updates_the_found_install() {
    local v r
    vers
    fresh_install --name gcp --prefix "$T/opt"
    export PATH="$T/opt/bin:$PATH"
    sed -i 's/^VERSION=.*/VERSION=0.0.0-old/' "$T/opt/bin/git-gcp"
    OUT=$("$ROOT/install.sh" 2>&1)
    assert_has "$OUT" "Updating the install found at $T/opt/bin (--name gcp --prefix $T/opt)"
    assert_row "ok $T/opt/bin/git-gcp replaced (0.0.0-old -> $v)"
    [ -z "$(ls -A "$HOME/.local/bin")" ] || fail "something installed into ~/.local/bin"
    OUT=$("$ROOT/install.sh" --check 2>&1)
    assert_row "ok $T/opt/bin/git-gcp same as this checkout ($v)"
}

t62_install_refuses_options_that_contradict_the_found_install() {
    local d=$HOME/.local v r
    vers
    fresh_install
    OUT=$("$ROOT/install.sh" --name gcp 2>&1); RC=$?
    assert_eq "$RC" 1 "$OUT"
    assert_has "$OUT" "Nothing installed."
    assert_row "FAIL found ~/.local/bin/git-credential-gtn-pass-agent (--name gtn-pass-agent --prefix ~/.local)"
    assert_has "$OUT" "You asked for --name gcp --prefix ~/.local."
    assert_eq "$(todo_cmds)" "rm -- $d/bin/git-credential-gtn-pass-agent $d/bin/git-gtn-pass-agent $d/share/git-credential-gtn-pass-agent/AGENT-RULES.md
rmdir -- $d/share/git-credential-gtn-pass-agent
./install.sh --name gcp"
    assert_lacks "$OUT" "Prerequisites:" "report goes on about an install that did not happen"
    [ ! -e "$d/bin/git-gcp" ] || fail "installed beside the found install"
    [ -f "$d/bin/git-gtn-pass-agent" ] || fail "found install touched"
    # The printed lines remove it, in plain bash; then the new name installs.
    run_todo
    [ ! -e "$d/bin/git-gtn-pass-agent" ] && [ ! -e "$d/share/git-credential-gtn-pass-agent" ] || fail "removal left files"
    OUT=$("$ROOT/install.sh" --name gcp 2>&1)
    assert_row "ok ~/.local/bin/git-gcp installed ($v)"
}

t63_install_refuses_when_several_installs_are_on_path() {
    fresh_install
    mkdir -p "$T/opt/bin"
    cp "$ROOT/git-credential-gtn-pass-agent" "$T/opt/bin/git-credential-gcp"
    export PATH="$T/opt/bin:$PATH"
    OUT=$("$ROOT/install.sh" 2>&1); RC=$?
    assert_eq "$RC" 1 "$OUT"
    assert_has "$OUT" "Nothing installed."
    assert_has "$OUT" "Several installs of this project are on PATH; keep one"
    assert_row "FAIL found $T/opt/bin/git-credential-gcp (--name gcp --prefix $T/opt)"
    assert_row "FAIL found ~/.local/bin/git-credential-gtn-pass-agent"
    assert_has "$(todo_cmds)" "rm -- $T/opt/bin/git-credential-gcp"
    [ ! -e "$T/opt/bin/git-gcp" ] || fail "installed although several were found"
    OUT=$("$ROOT/install.sh" --check 2>&1); RC=$?
    assert_eq "$RC" 1
    assert_has "$OUT" "Several installs of this project are on PATH"
}

t65_rules_carry_a_version_of_their_own() {
    local r
    r=$(sed -n 's/^Version: //p' "$ROOT/AGENT-RULES.md")
    [[ $r =~ ^[1-9][0-9]*$ ]] || fail "AGENT-RULES.md: Version: [$r] is not a positive integer"
}

t64_install_validates_name_and_prefix() {
    local n
    rm -f "$HOME/.local/bin/"git-*
    for n in Gcp -x a/b "" "a b" "a.b"; do
        OUT=$("$ROOT/install.sh" --name "$n" 2>&1); RC=$?
        assert_eq "$RC" 2 "--name [$n]: $OUT"
        assert_has "$OUT" "use lowercase letters, digits and hyphens"
    done
    OUT=$("$ROOT/install.sh" --prefix rel/dir 2>&1); RC=$?
    assert_eq "$RC" 2 "$OUT"
    assert_has "$OUT" "give an absolute path"
    OUT=$("$ROOT/install.sh" --name 2>&1); RC=$?
    assert_eq "$RC" 2 "$OUT"
    [ -z "$(ls -A "$HOME/.local/bin")" ] || fail "installed despite a bad option"
}

t66_install_lists_the_helpers_per_host() {
    # System config counts, in git's order before global; repository config not.
    unset GIT_CONFIG_NOSYSTEM
    export GIT_CONFIG_SYSTEM=$T/gitconfig-system
    git config --system credential.https://github.com.helper '!echo other'
    git config --system credential.https://codeberg.org.helper cache
    git config --global --add credential.https://github.com.helper gtn-pass-agent
    git config --global --add credential.https://gitlab.example.com.helper store
    new_repo "$T/r"
    git -C "$T/r" config credential.https://codeberg.org.helper gtn-pass-agent
    fresh_install github.com gitlab.example.com codeberg.org
    OUT=$(cd "$T/r" && "$ROOT/install.sh" github.com gitlab.example.com codeberg.org 2>&1); RC=$?
    assert_eq "$RC" 1 "$OUT"
    assert_row "https://github.com runs !echo other, from $T/gitconfig-system (credential.https://github.com.helper)"
    assert_row "warn https://github.com gtn-pass-agent is registered 2 times; remove the duplicates"
    assert_row "warn https://github.com gtn-pass-agent runs after: !echo other; an answer from those wins"
    assert_row "FAIL https://gitlab.example.com runs storing helper store, from ~/.gitconfig (credential.https://gitlab.example.com.helper)"
    assert_row "ok https://gitlab.example.com gtn-pass-agent registered"
    assert_has "$OUT" "Remove the storing helper store from ~/.gitconfig"
    assert_row "FAIL https://codeberg.org gtn-pass-agent not registered"
    assert_row "FAIL https://codeberg.org runs storing helper cache, from $T/gitconfig-system (credential.https://codeberg.org.helper)"
    assert_eq "$(todo_cmds)" "git config --global --fixed-value --unset-all credential.https://gitlab.example.com.helper store
git config --file $T/gitconfig-system --fixed-value --unset-all credential.https://codeberg.org.helper cache
git config --global credential.https://codeberg.org.helper gtn-pass-agent
./install.sh --check github.com gitlab.example.com codeberg.org"
    # The printed commands, run in plain bash, leave only the warnings.
    run_todo
    OUT=$("$ROOT/install.sh" --check github.com gitlab.example.com codeberg.org 2>&1); RC=$?
    assert_eq "$RC" 0 "$OUT"
    lacks_row "runs storing helper"
    assert_row "ok https://codeberg.org gtn-pass-agent registered"
    assert_has "$OUT" "Nothing to do."
}

t67_install_per_host_check_honours_reset_and_name() {
    # A bare storing helper applies to every host, unless an empty value resets
    # the list before the host's own helper.
    git config --global --add credential.helper cache
    fresh_install github.com
    assert_row "FAIL https://github.com runs storing helper cache, from ~/.gitconfig (credential.helper)"
    git config --global --unset credential.https://github.com.helper
    git config --global --add credential.https://github.com.helper ""
    git config --global --add credential.https://github.com.helper gtn-pass-agent
    OUT=$("$ROOT/install.sh" github.com 2>&1)
    lacks_row "runs storing helper"
    assert_row "ok https://github.com gtn-pass-agent registered"
    # Under another name, gtn-pass-agent is someone else's helper.
    fresh_install --name gcp --prefix "$T/opt" github.com
    assert_row "https://github.com runs gtn-pass-agent, from ~/.gitconfig"
    assert_row "FAIL https://github.com gcp not registered"
    assert_has "$(todo_cmds)" "git config --global --add credential.https://github.com.helper gcp"
}

t68_install_and_check_judge_helpers_alike() {
    local f
    for f in matches helper_kind; do
        sed -n "/^$f() {/,/^}/p" "$ROOT/install.sh" > "$T/a"
        sed -n "/^$f() {/,/^}/p" "$ROOT/git-gtn-pass-agent" > "$T/b"
        [ -s "$T/a" ] || fail "$f not found in install.sh"
        cmp -s "$T/a" "$T/b" || fail "$f differs between install.sh and git-gtn-pass-agent"
    done
}

t69_check_before_install_says_not_installed_not_path() {
    local o=$T/opt
    rm -f "$HOME/.local/bin/"git-*
    OUT=$("$ROOT/install.sh" --check 2>&1); RC=$?
    assert_eq "$RC" 1
    assert_row "FAIL PATH git-credential-gtn-pass-agent is not installed in ~/.local/bin, which is on PATH"
    assert_row "FAIL PATH git-gtn-pass-agent is not installed in ~/.local/bin, which is on PATH"
    [[ $OUT != *"is not on PATH"* ]] || fail "PATH blamed for a missing install: $OUT"
    OUT=$("$ROOT/install.sh" --check --name gcp --prefix "$o" 2>&1); RC=$?
    assert_eq "$RC" 1
    assert_row "FAIL PATH git-credential-gcp is not installed in $o/bin, and $o/bin is not on PATH"
    assert_has "$OUT" "1. Add $o/bin to PATH, in your shell's startup file."
    assert_has "$OUT" "2. Install the files; its report should end with \"Nothing to do\":"
    assert_eq "$(todo_cmds)" "./install.sh --name gcp --prefix $o"
}

t70_install_registration_replaces_or_adds() {
    # One value under the host's key: git config replaces it. Several: --add.
    git config --global credential.https://github.com.helper pass-agent
    fresh_install github.com
    assert_has "$OUT" "1. Register the helper for github.com (replaces pass-agent under the same key):"
    run_todo
    assert_eq "$(git config --global --get-all credential.https://github.com.helper)" gtn-pass-agent
    git config --global --unset-all credential.https://github.com.helper
    git config --global --add credential.https://github.com.helper '!echo a'
    git config --global --add credential.https://github.com.helper '!echo b'
    OUT=$("$ROOT/install.sh" --check github.com 2>&1)
    assert_has "$OUT" "1. Register the helper for github.com (adds it to the 2 helpers under the same key):"
    run_todo
    OUT=$("$ROOT/install.sh" --check github.com 2>&1); RC=$?
    assert_eq "$RC" 0 "$OUT"
    assert_row "warn https://github.com gtn-pass-agent runs after: !echo a !echo b; an answer from those wins"
}

t72_install_step_comes_last_and_ends_the_list() {
    # Registrations first, the install last: its report has nothing left.
    rm -f "$HOME/.local/bin/"git-*
    git config --global --unset credential.https://gitlab.example.com.helper
    OUT=$("$ROOT/install.sh" --check github.com gitlab.example.com 2>&1); RC=$?
    assert_eq "$RC" 1
    assert_eq "$(todo_cmds)" "git config --global credential.https://gitlab.example.com.helper gtn-pass-agent
./install.sh github.com gitlab.example.com"
    assert_lacks "$OUT" "Check again"
    OUT=$(todo_cmds | bash 2>&1); RC=$?
    assert_eq "$RC" 0 "$OUT"
    assert_has "$OUT" "Nothing to do."
}

t71_install_colours_only_a_terminal() {
    fresh_install
    assert_lacks "$OUT" $'\e[' "colour in a pipe"
    command -v script >/dev/null || skip "script (util-linux) not found"
    OUT=$(TERM=xterm script -qec "$(printf '%q' "$ROOT/install.sh") --check" /dev/null)
    assert_has "$OUT" $'\e[32mok' "no colour on a terminal"
    OUT=$(NO_COLOR=1 TERM=xterm script -qec "$(printf '%q' "$ROOT/install.sh") --check" /dev/null)
    assert_lacks "$OUT" $'\e[' "colour despite NO_COLOR"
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
