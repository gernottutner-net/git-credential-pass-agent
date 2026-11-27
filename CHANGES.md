# Changes

All notable changes to this project. Versions follow [semver](https://semver.org/); below 1.0.0 the configuration keys may still change.

## [Unreleased]

### 2026-11-27

#### Added
- Test suite `tests/run.sh`, offline: temporary `HOME`, a stub `pass`, fake stores and local HTTP servers for real git traffic. Covers both failure messages, `store`/`erase` as no-ops, host-scoped entries against other hosts and redirects, `git clone -c credential.passEntry=…`, a wrong `PASSWORD_STORE_DIR`, entries starting with `-`, and that git ignores a helper's exit code.
- `git-credential-pass-agent --version`.
- `git-credential-pass-agent`, the helper: answers git's `get` with the first line of a pass entry, from a store pinned in git config and an entry the repository names explicitly.

#### Decisions
- No https-only restriction in 0.1.0: it would add a configuration key that has to stay stable, and the helper only runs for URLs the user registered.
- Entries are looked up per host with `git config --get-urlmatch`: a scoped `credential.<url>.passEntry` binds an entry to its host; a plain `credential.passEntry` still matches every host. The entry's path in the store is never compared with the host.
- The store comes from `credential.passStore`, default `~/.password-store`, never from `PASSWORD_STORE_DIR`.
- Licence GPL-3.0-or-later: every copy passed on, changed or not, stays open source with its source. Chosen over MIT and BSD, which allow closed redistribution, and over LGPL, which is made for linked libraries.

#### Notes
- A missing store, a store root without `.gpg-id` and an empty first line get their own messages, in addition to "no entry" and "did not decrypt".
