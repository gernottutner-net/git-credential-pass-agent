# Changes

All notable changes to this project. Versions follow [semver](https://semver.org/); below 1.0.0 the configuration keys may still change.

## [Unreleased]

### 2026-12-05

#### Added
- README "Security model and limits" and docs/design.md, "What an agent sees": in normal use the token passes from the helper to git through a pipe and an agent sees only git's output; the agent runs as the user, so `pass show`, `git credential fill` or the helper run by hand would print it, and only the agent rules stop that. Tests asserting the token is absent from the output of git and `check`, and the behaviour of git's trace variables, are marked TODO.

## [0.2.0] - 2026-12-01 — A fancy install to-do list

### 2026-12-01

#### Changed
- README install diagram follows the new report: ok, warn or FAIL per item, then To do with the install last; the user runs the steps under To do until the last step's report says "Nothing to do"; pinning the store is optional, beside the rules import; the check names pass ≥ 1.7. No font list in the diagram's init line, as in the request diagram, since GitHub cut off text with one.
- README: the install commands also in the opening, above the contents, with a pointer to the steps under "To do"; they stay under "Install" as well. `dev/releasing.md` names both clone lines for the version bump.

### 2026-11-30

#### Changed
- `install.sh` report: one line per item with `ok`, `warn` or `FAIL` in a column, as in `check`; installed files shown with their full paths and compared with the checkout. It ends with "To do": one numbered step per `FAIL`, each with its exact command on a line of its own; the last step is the install when one is due, whose own report then ends with "Nothing to do.", and otherwise a re-run of the report. Or "Nothing to do." Warnings with a fix go under "Optional", above it. Before, the commands sat in the middle of the sections, among hints that needed nothing done. A registration that replaces another helper under the same key says so; under a key with several helpers the command uses `--add`. A storing helper now gets its removal command, from the file that sets it. git and pass older than the tested versions are a warning, "not tested", instead of a failure; pass's version is now compared too. Colour on a terminal only, off with `NO_COLOR`.
- Tests: the setup drops the user's own `PATH` entries and refuses to run while an install of this project is still on `PATH`. Before, with an install in `~/.local/bin`, the install tests found it through the inherited `PATH`, and `install.sh` rewrote the user's installed files with the checkout's.
- `dev/releasing.md`, "GitHub releases": the install lines in the release notes are clone and `./install.sh` only, without `git verify-tag`. In a fresh clone `gpg.ssh.allowedSignersFile` is not set, so `git verify-tag` failed and the `&&` chain never reached `./install.sh`. The README section "Verifying a release" stays for those who check by hand.

## [0.1.1] - 2026-11-30 — PATH message before install

### 2026-11-30

#### Changed
- `install.sh`: when the helper or the command is not installed in `<prefix>/bin`, the PATH line says so ("is not installed in `<prefix>/bin`, which is on PATH: run ./install.sh") and asks to add the directory to PATH only if it is missing there. Before, `./install.sh --check` ahead of the first install reported "is not on PATH: add ~/.local/bin to PATH" even with `~/.local/bin` on PATH. The printed command carries `--name` and `--prefix` when they differ from the defaults.

### 2026-11-29

#### Changed
- `dev/releasing.md`, "Announcing": posts start with "Release Announcement:" and an empty line, then the README title, the project name with version and release name; one hashtag set on Mastodon and X, `#Git #pass #AgenticCoding #InfoSec`; separate templates for Mastodon and X.
- README install diagram: placeholders in commands written as `ENTRY`, `URL`, `NAME` and `DIR`; GitHub dropped `<entry>`, `<url>`, `<n>` and `<dir>`, which left the clone and config lines without their arguments. An info box under "Once per repository" says what `ENTRY` and `URL` stand for, with an example of each.
- README "What it does": the request diagram ends the failure path with a second robot, the agent running the check, instead of an arrow back to the first one, which GitHub laid out bottom-up with the robot under the failure path; placeholders are written as words (`the entry`, `the token`), since GitHub dropped `<entry>` and `<token>`; no font list in the diagram's init line, since GitHub sized the boxes for another font and cut off text.

## [0.1.0] - 2026-11-29 — one token per repository

### 2026-11-29

#### Added
- `allowed_signers` holds the release-signing key, so `git verify-tag` can check the release tags.
- README "What it does": a Mermaid diagram of one request, in the colours of the banner, starting from a coding agent drawn as the banner's ASCII robot: its `git push`, git's `get` to the helper, the git config keys it reads, the pinned store, the answer on stdout or the reason on stderr, `store` ignored, and on failure the agent running `git gtn-pass-agent check`, as the imported AGENT-RULES.md tells it to.
- README: "Add a host later": a new host needs only its registration, no new install; `./install.sh --check <host>...` shows what is still missing.

#### Changed
- `dev/releasing.md`: the key setup keeps the key's path in one variable, chosen by the maintainer, creates the key with `-a 100`, notes that the `-C` label becomes public, and writes the `allowed_signers` line from `git config user.email` and the public key.
- `install.sh <host>...` lists, for each host, every credential helper git runs for `https://<host>` from system and global config, in git's order and with the same URL matching as `check`, honouring the empty-value reset. A storing helper there is reported as missing, as is a missing registration; another helper running before this one, or this one registered twice, gets a warning. Before, it looked only at a bare `credential.helper` in global config, missed `gnome-keyring`, and saw a registration only under its exact `https://<host>` key. Without hosts it still reports a storing helper that applies to every host, now from system config too. `install.sh` and `git gtn-pass-agent check` share one list of storing helpers; a test keeps it identical.

### 2026-11-28

#### Added
- `install.sh --name <name> --prefix <dir>`, against a clash with another command named `gtn-pass-agent` or for another location; defaults `gtn-pass-agent` and `~/.local`. It installs `git-credential-<name>` and `git-<name>` into `<prefix>/bin` and the rules into `<prefix>/share/git-credential-<name>/`, and every command it prints uses the name. The scripts are copied unchanged and take their names from their file names; the agent rules are installed with the name filled in, so they name the exact command. Names are lowercase letters, digits and hyphens.
- `install.sh` without options finds an earlier install on PATH and updates it. Several installs found, or a name or prefix that contradicts the one found, install nothing: it lists them, prints the `rm` lines for the old install and stops. It never deletes.
- `AGENT-RULES.md` carries a `Version:` line of its own, an integer starting at 1, raised only when the rules change, not with the scripts' version. `install.sh` reports it on replace and in `--check`, as it does the scripts' versions.
- README install diagram: an info box beside `install.sh` with its options (`--name`, `--prefix`, `--check`) and the update on a run without options.
- Test cases for `--name` and `--prefix`: install and `--check`, a renamed helper and `check` running under the new name, an update found on PATH, a contradicting option, several installs, invalid names and prefixes.
- Test case for how git finds a helper registered by name: exec path before PATH, then PATH order, extra words passed on.
- Test cases for `install.sh`: an earlier copy replaced with its versions reported, a foreign file, a symlink and a directory refused with nothing installed.

#### Changed
- `git gtn-pass-agent check` takes the helper's name and the expected install directory from its own path instead of `~/.local/bin`.
- The commands are renamed to carry a `gtn-` prefix, against a clash with another tool: the helper is `git-credential-gtn-pass-agent` (registered as `credential.<url>.helper gtn-pass-agent`), the companion command `git gtn-pass-agent`, and the rules go to `~/.local/share/git-credential-gtn-pass-agent/`. The project and repository keep the name git-credential-pass-agent; the configuration keys are unchanged.
- `install.sh` no longer overwrites what it finds blindly. It replaces earlier copies of this project (recognised by the project URL) and reports `replaced: … (old -> new)` or `unchanged: …`. If a target path holds a file from elsewhere, a symlink or a directory, it installs none of the three files, names each path and exits 1; `--check` reports such a path as `IN THE WAY`. Before, `install` overwrote any file there, and copied into a directory of the same name.
- README install diagram: in the colours of the banner, with `install.sh` drawn as its own box showing the three files it puts in place, what it checks and what it reports.

### 2026-11-27

#### Added
- `dev/releasing.md`, adapted from [ansible-agent-sandbox](https://github.com/gernottutner-net/ansible-agent-sandbox): what a tag means, which version for which change (configuration keys, messages, `check` output and agent rules count as behaviour), the release steps with the maintainer signing the tag by hand, GitHub releases and announcements.
- `docs/social-preview.svg` and `docs/social-preview.png` (1280×640) for GitHub's social preview: the robot, title and `check` lines stacked and centred. The PNG is rendered from the SVG with headless Chromium and uploaded by hand under Settings → Social preview.
- `tools/make-banner.py` generates `docs/banner.svg` (and, with `--layout social`, the social preview) with all text converted to paths from IBM Plex Mono, so the banner needs no font and looks the same on GitHub everywhere. Its build dependencies, fonttools and brotli, are pinned with hashes in `tools/requirements-banner.txt`; the fonts are not part of the repository.
- `docs/banner.svg`: the README banner, an ASCII robot holding a key beside the title, in the amber terminal style of gernottutner.net.
- `allowed_signers`, a placeholder until the release-signing key exists.
- `docs/design.md`: the decisions behind the helper, `check` and `install.sh`, and the facts about git's behaviour, each with the test that backs it.
- README, titled "A Git Credential Helper for My Agents", with a banner, a personal opening and a flowchart of installation and repository setup. It covers install, repository setup, configuration keys, `check`, use with coding agents, security model and limits, troubleshooting, a comparison with pass-git-helper, and how to verify a signed release.
- Test cases for three facts the docs state: a storing helper hands one repository's token to another unless `useHttpPath` is set, a clone run inside a repository gets no token, git calls `store` after a successful authentication.
- Test cases for `install.sh`: copies and modes, `--check` before install and after an in-place change, `~/.gitconfig` left untouched, missing registrations printed, an unpinned store, PATH order, a storing helper, the rules import.
- `AGENT-RULES.md`: seven rules for agent sessions (run `git pass-agent check` on an authentication failure and stop, never open the store by hand, never print a token, never change the credential configuration, never `git credential approve`, ask from inside the repository, contact no other host from there). `install.sh` installs it to `~/.local/share/git-credential-pass-agent/`.
- `install.sh [--check] [<host>...]`: installs both scripts to `~/.local/bin` and the agent rules, then reports git and pass versions, PATH order, the store, a global storing helper, the registrations for the hosts given and whether the rules are imported in `~/.claude/CLAUDE.md`. `--check` reports installed copies that are missing or differ, and copies nothing.
- Test cases for `git pass-agent check`. The test server now hands authenticated requests to `git http-backend`, so clones and dry-run pushes run over git's smart HTTP protocol; `--read-only` answers pushes with 403.
- `git pass-agent check [--offline] [<remote>]`: read-only diagnosis of one repository, one line per item with its fix, exit 1 if any item fails. Checks which helper git runs, the remote's scheme, the helpers that apply to its URL (pass-agent registered, no storing helper, no duplicate), the store, the entry (warns when bound to no host), that it decrypts (reports the token's length only), and authentication with a dry-run push. A remote URL with a password in it fails and is shown redacted.
- Test suite `tests/run.sh`, offline: temporary `HOME`, a stub `pass`, fake stores and local HTTP servers for real git traffic. Covers both failure messages, `store`/`erase` as no-ops, host-scoped entries against other hosts and redirects, `git clone -c credential.passEntry=…`, a wrong `PASSWORD_STORE_DIR`, entries starting with `-`, and that git ignores a helper's exit code.
- `git-credential-pass-agent --version`.
- `git-credential-pass-agent`, the helper: answers git's `get` with the first line of a pass entry, from a store pinned in git config and an entry the repository names explicitly.

#### Decisions
- Releases follow [ansible-agent-sandbox](https://github.com/gernottutner-net/ansible-agent-sandbox): commit `Release vX.Y.Z — <name>`, tag message `vX.Y.Z — <name>`, CHANGES heading `## [x.y.z] - <date> — <name>`, one GitHub release per tag, and the README's install line pinned to the latest tag. The maintainer's signing-key setup moved from the README to `dev/releasing.md`.
- The banner's text is drawn as glyph outlines rather than with an embedded font: GitHub serves repository files with `Content-Security-Policy: default-src 'none'`, which may block fonts in an SVG.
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
