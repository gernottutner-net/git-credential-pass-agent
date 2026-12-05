# Design

Why git-credential-pass-agent works the way it does. Setup and use are in the [README](../README.md); this note records the decisions and the evidence behind them. Statements about git's behaviour are backed by cases in `tests/run.sh`, named in brackets, and were run on git 2.34.1.

## Contents

- [The problem](#the-problem)
- [Principles](#principles)
- [How git calls a helper](#how-git-calls-a-helper)
- [Decisions](#decisions)
  - [The store is pinned in git config](#the-store-is-pinned-in-git-config)
  - [Entries are named, never derived](#entries-are-named-never-derived)
  - [Entries can be bound to a host, but are not compared with it](#entries-can-be-bound-to-a-host-but-are-not-compared-with-it)
  - [store and erase are no-ops](#store-and-erase-are-no-ops)
  - [Failures are told apart](#failures-are-told-apart)
  - [Exit 0 on every failure](#exit-0-on-every-failure)
  - [gpg's stderr never mixes with the token](#gpgs-stderr-never-mixes-with-the-token)
  - [Only the first line is the token](#only-the-first-line-is-the-token)
  - [No https-only restriction yet](#no-https-only-restriction-yet)
- [git gtn-pass-agent check](#git-gtn-pass-agent-check)
- [What an agent sees](#what-an-agent-sees)
- [install.sh](#installsh)
- [Facts established by testing](#facts-established-by-testing)

## The problem

`pass` selects its store through `PASSWORD_STORE_DIR`. Anything that calls `pass show` bare inherits whichever store the launching shell had selected. For a person at a prompt that is fine. For git, an editor or an agent started from another shell, it is a latent failure: the lookup runs against the wrong store and reports a missing entry.

Credential helpers written inline in `.git/config` make this worse: each repository carries its own copy, and copies drift. One of them is enough to fail a push months later.

The second failure that shaped this helper was a message. A helper that reported a locked GPG key as "no entry" sent an agent into the store to check the entry by hand, and the token ended up in a session transcript. Nothing in the store was wrong; the message was.

## Principles

1. **Which store a token lives in is a property of the token**, never of the shell that started git.
2. **The helper is the boundary.** Nobody, person or agent, should need to open the store to understand a failure. If the helper's message is not enough to act on, the helper is defective.
3. **Never print a secret to verify one.** Lengths, redaction and authenticated dry runs are enough.

## How git calls a helper

A helper value without a leading `!` or `/` is run as `git credential-<value>`, so `gtn-pass-agent` runs `git-credential-gtn-pass-agent` from `PATH`. The operation arrives as the first argument: `get` before authentication, `store` after it succeeds, `erase` after it fails [t24]. The request comes on stdin as `key=value` lines up to a blank line:

```
protocol=https
host=github.com

```

The answer goes to stdout in the same shape. git stops asking helpers once it has a username and a password. Helpers are tried in config order, system, global, local, command line; an empty value resets the list.

## Decisions

### The store is pinned in git config

`credential.passStore`, read with `git config --type=path`, so `~` works. If it is unset the helper uses `~/.password-store`, pass's own default. It never reads `PASSWORD_STORE_DIR` [t11]: that variable is exactly the shell state the helper exists to be independent of. Every message names the store in use.

### Entries are named, never derived

Each repository names its entry. Deriving a name from the host and repository name would need a naming convention in the store, and stores have none: two entries for one project, names that follow a working directory rather than the remote path. Guessing does not merely miss. It can hit the wrong entry and authenticate a repository with another repository's token. One `git config` line per repository is the price of never doing that.

### Entries can be bound to a host, but are not compared with it

The entry is looked up with `git config --get-urlmatch credential.passEntry <protocol>://<host>`. A scoped `credential.https://github.com.passEntry` applies to that host only [t04, t05]; a plain `credential.passEntry` applies to every host [t06], wins over nothing scoped [t21], and keeps working for anything that passes `-c credential.passEntry=…` [t10].

A plain entry is a documented limit, not a defect: inside the repository it is offered to every registered host that asks, including after a redirect [t05, t06]. Binding it to the host closes that.

The helper does not compare the entry's path in the store with the host. That would make the store's directory layout part of the helper's contract, which is the naming convention the previous section rules out. The binding lives in git config, where the user wrote it.

### store and erase are no-ops

git calls `store` after every successful authentication [t24]. A helper that honoured it would be invited to write into a store that is curated by hand. Ignoring `store` and `erase` also means there is no cache, so two repositories on one host can never hand each other their tokens [t01, t02, t09].

### Failures are told apart

"No entry" is a configuration error: `passEntry` names something that was never created [t08]. "Exists but did not decrypt" is the GPG key: locked, or no pinentry reachable [t07]. They need different fixes, and a message that covers both sends its reader to the wrong one. The helper tests for the file first, and shows gpg's own stderr, indented, when decryption fails, because gpg names the cause. A missing store [t17], a store root without `.gpg-id` [t16] and an empty first line [t18] get their own messages for the same reason.

### Exit 0 on every failure

A helper with nothing to offer says nothing on stdout and exits 0. git then asks its next helper or prompts. git does not treat a helper's exit code as a verdict: with a helper exiting 3 followed by this one, git took the second answer and succeeded [t14]. A non-zero exit would tell git nothing, so the helper does not use one.

### gpg's stderr never mixes with the token

`pass show` runs with stderr redirected to a temporary file, never merged into the captured output. With `2>&1`, a gpg warning on a successful decrypt would become line one, and line one is what the helper hands git as the password [t13]. `--` before the entry keeps a name that starts with `-` from being read as an option [t12].

### Only the first line is the token

pass convention puts the secret on line one and metadata below. Only line one is sent [t15].

### No https-only restriction yet

Answering only for `protocol=https` would be defence in depth, but it needs a configuration key to opt out (the test suite talks plain HTTP to 127.0.0.1), and configuration keys have to be stable before 1.0. The helper runs only for URLs the user registered, and registrations are `https://` in practice. Revisit after 0.1.0.

## git gtn-pass-agent check

`check` answers the question an agent would otherwise answer by opening the store: why did authentication fail? It is read-only and never prints a token.

- It asks the **installed helper** for the token and parses the answer in its own process, printing only the length. That tests what git actually runs, and reuses the helper's failure messages instead of duplicating its logic.
- It decides which credential helpers apply to the remote with git's own URL matching (`--get-urlmatch` on a one-entry config file per registration), honouring the empty-value reset. Exotic cases of git's credential matching may still differ.
- It proves authentication with `git push --dry-run --no-verify`: a public repository answers `git ls-remote` anonymously, so only a push proves the token works. A dry run changes nothing. A rejected push still proves authentication; a 403 means a read-only token or missing push permission, and is a warning [t32].
- A remote URL with a password in it fails and is shown redacted [t42].

## What an agent sees

In normal use, nothing: the helper hands the token to git on its stdout, git reads it through a pipe and sends it to the remote, and an agent sees only git's output. `check` prints the length. TODO: no test yet asserts that the token is absent from the output of `git push`, `git ls-remote` and `check`; until one does, this is design intent, not an established fact. Whether git's trace variables (`GIT_TRACE_CURL` and others) hide the token is also untested (TODO).

The boundary is the helper's output, not the operating system. The agent runs as the user, with the same store and gpg-agent, and anything that asks for the token directly gets it in clear: `git credential fill` and the helper run by hand both print it [t13, t22], and so does `pass show`. Principles 2 and 3 make that unnecessary; the agent rules forbid it. Enforcing it would need a separation the agent cannot reach past, such as another OS user or a gpg key that asks for confirmation on every decrypt. That is outside this project.

## install.sh

It copies files and reports; it never edits `~/.gitconfig` or `~/.claude/CLAUDE.md` [t52]. Registrations and imports are workstation state, and a script changing them is a repository changing the machine without a decision. Hosts are arguments, not a built-in list. The installed commands are named `git-credential-gtn-pass-agent` and `git-gtn-pass-agent`, not after the project: `pass-agent` is a name another tool could plausibly use, and the registration holds only a name: git runs the first `git-credential-<name>` in its exec path or on PATH [t25]. It overwrites only earlier copies of this project, recognised by the project URL every file carries [t56]. A file without it, a symlink or a directory at one of the three paths stops the whole install before anything is copied [t57, t58]: a half-installed pair of scripts from two versions would be worse than none. A replaced copy gets no backup; the report shows the old and new version. `--check` compares the installed copies with the checkout and copies nothing [t51].

`--name` and `--prefix` exist for a name clash or another location [t59]. The scripts are copied byte for byte and take their names from their file names: `git-<name>` uses `git-credential-<name>` as its helper, `<name>` as the registration value and its own directory as the install to compare with [t60]. So the installed scripts are still the bytes of the signed tag. The agent rules are the exception: they are installed with the name filled in for `gtn-pass-agent`, because an agent should read the exact command it is to run, not work it out. Under the default name they too are identical to the checkout; under another name `--check` compares them with the checkout's text with the name filled in.

For each host named, it lists the credential helpers that apply to `https://<host>` from system and global config, in the order git runs them, honouring the empty-value reset; repository config is left out, since `install.sh` is about no one repository [t66, t67]. It judges them with the same `matches` and `helper_kind` as `check`, and a test keeps the two copies identical [t68]: a storing helper or a missing registration is reported as missing, another helper before this one or a duplicate registration is a warning. "This one" is the installed name, so after `--name gcp` a registration of `gtn-pass-agent` counts as another helper [t67].

The report is read by people and by agents, and it has to say what to do, not leave it to be picked out. The sections only diagnose: one line per item, with `ok`, `warn` or `FAIL` in a column of its own, the words `check` uses. Every `FAIL` adds a numbered step under "To do", and "To do" comes last, so it is what stays on screen when the run ends. Each step holds the literal command, on a line of its own. An install, when one is due, is always the last step: its own report is the check, and everything else (registrations, PATH, moving a file away) can be done before it, so that report ends with "Nothing to do." instead of a new list numbered from 1 again [t72]. Otherwise the last step runs the report again. The tests run the printed commands in plain bash and expect "Nothing to do." afterwards [t52, t62, t66, t72]. A `warn` with a fix adds an item under "Optional" and leaves the exit code at 0 [t53]. A registration under a key that already holds one value replaces it, under a key with several the step uses `--add` [t70]. A storing helper is removed from the file that sets it, with `--fixed-value`, so only that value goes [t54, t66]; where the file is not writable, the command starts with `sudo`. git and pass older than the tested versions are a warning, "not tested", not a failure: they may well work, and the supported versions say what is tested. Colour only on a terminal, and not with `NO_COLOR` [t71].

A later run finds the install by searching PATH for a file `<prefix>/bin/git-credential-<name>` that carries the project URL, rather than through a state file that could go stale. Without options it updates what it found [t61]. Options that contradict the found install, or several installs found, stop it before anything is copied; it lists them and prints `rm` lines, and the report ends there, because it would be about an install that did not happen [t62, t63]. It never deletes: removing a working install is the user's decision. An install outside PATH is not found, but git could not run it either, and the report flags PATH. Names are restricted to lowercase letters, digits and hyphens, so they are safe in file names, git config values and the commands it prints [t64].

## Facts established by testing

On git 2.34.1, with fake stores and tokens:

- Two repositories on one host each get their own token, with or without `credential.useHttpPath` [t01, t02].
- With `helper = store` configured before this helper and a `git credential approve` in repository A, repository B received A's token. With `useHttpPath` it did not [t22].
- A plain entry was sent to another registered host when asked from inside the repository, by `git credential fill`, by `git ls-remote <url>`, and after an HTTP 302 from the right remote to the other host. A scoped entry was sent in none of these cases [t04, t05, t06]. `-c http.followRedirects=false` also stopped the redirect [t05].
- A clone run inside a repository got no token: git points it at the new repository's config [t23].
- `git clone -c credential.passEntry=<entry> <url>` authenticates and keeps the entry in the new clone's config [t10].
- A helper's exit code does not abort git [t14].
- `git credential fill` and the helper run directly print the token in clear [t13, t22].
- git calls `store` after a successful authentication [t24].
- A helper registered by name runs as the first `git-credential-<name>` found, in git's exec path before PATH and then in PATH order; further words in the value are passed on before the operation [t25].
