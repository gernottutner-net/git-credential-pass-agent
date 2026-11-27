# Changes

All notable changes to this project. Versions follow [semver](https://semver.org/); below 1.0.0 the configuration keys may still change.

## [Unreleased]

### 2026-11-27

#### Added
- Test cases for `install.sh`: copies and modes, `--check` before install and after an in-place change, `~/.gitconfig` left untouched, missing registrations printed, an unpinned store, PATH order, a storing helper, the rules import.
- `AGENT-RULES.md`: seven rules for agent sessions (run `git pass-agent check` on an authentication failure and stop, never open the store by hand, never print a token, never change the credential configuration, never `git credential approve`, ask from inside the repository, contact no other host from there). `install.sh` installs it to `~/.local/share/git-credential-pass-agent/`.
- `install.sh [--check] [<host>...]`: installs both scripts to `~/.local/bin` and the agent rules, then reports git and pass versions, PATH order, the store, a global storing helper, the registrations for the hosts given and whether the rules are imported in `~/.claude/CLAUDE.md`. `--check` reports installed copies that are missing or differ, and copies nothing.
- Test cases for `git pass-agent check`. The test server now hands authenticated requests to `git http-backend`, so clones and dry-run pushes run over git's smart HTTP protocol; `--read-only` answers pushes with 403.
- `git pass-agent check [--offline] [<remote>]`: read-only diagnosis of one repository, one line per item with its fix, exit 1 if any item fails. Checks which helper git runs, the remote's scheme, the helpers that apply to its URL (pass-agent registered, no storing helper, no duplicate), the store, the entry (warns when bound to no host), that it decrypts (reports the token's length only), and authentication with a dry-run push. A remote URL with a password in it fails and is shown redacted.
- Test suite `tests/run.sh`, offline: temporary `HOME`, a stub `pass`, fake stores and local HTTP servers for real git traffic. Covers both failure messages, `store`/`erase` as no-ops, host-scoped entries against other hosts and redirects, `git clone -c credential.passEntry=…`, a wrong `PASSWORD_STORE_DIR`, entries starting with `-`, and that git ignores a helper's exit code.
- `git-credential-pass-agent --version`.
- `git-credential-pass-agent`, the helper: answers git's `get` with the first line of a pass entry, from a store pinned in git config and an entry the repository names explicitly.

#### Decisions
- `install.sh` never edits `~/.gitconfig` or `~/.claude/CLAUDE.md`: it prints the lines to add. Hosts are its arguments, not a built-in list.
- `AGENT-RULES.md` gets no TOC: it is a seven-line file loaded into agent sessions.
- `check` proves authentication with `git push --dry-run`, not `git ls-remote`: a public repository answers ls-remote anonymously. A rejected push still counts as authenticated; a 403 is reported as "read-only token or no push permission", a warning, not a failure.
- `check` asks the installed helper for the token and parses the answer itself, so it tests what git runs and shares the helper's failure messages.
- No https-only restriction in 0.1.0: it would add a configuration key that has to stay stable, and the helper only runs for URLs the user registered.
- Entries are looked up per host with `git config --get-urlmatch`: a scoped `credential.<url>.passEntry` binds an entry to its host; a plain `credential.passEntry` still matches every host. The entry's path in the store is never compared with the host.
- The store comes from `credential.passStore`, default `~/.password-store`, never from `PASSWORD_STORE_DIR`.
- Licence GPL-3.0-or-later: every copy passed on, changed or not, stays open source with its source. Chosen over MIT and BSD, which allow closed redistribution, and over LGPL, which is made for linked libraries.

#### Notes
- A missing store, a store root without `.gpg-id` and an empty first line get their own messages, in addition to "no entry" and "did not decrypt".
