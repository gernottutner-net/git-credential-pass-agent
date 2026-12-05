<p align="center"><img src="docs/banner.svg" alt="A Git Credential Helper for My Agents" width="100%"></p>

# A Git Credential Helper for My Agents

Hello! This is the git credential helper I built for my cute agents. Their repository tokens live in a pass store of their own, apart from my personal passwords. Is that a good idea? I'm honestly not sure, but it works pretty nicely. If you see a flaw, please open an issue.

`git-credential-pass-agent` is a git credential helper that hands git a token from a [pass](https://www.passwordstore.org/) store: a store of its own, as here, or your only one. The store is pinned in git config, and every repository names its own entry explicitly, optionally bound to one host. It stores nothing, derives nothing, and when it cannot answer it says exactly why. `git gtn-pass-agent check` diagnoses a repository's setup without printing a token, which makes it safe to hand to a coding agent.

The project is called git-credential-pass-agent; the commands it installs carry a `gtn-` prefix, `git-credential-gtn-pass-agent` and `git gtn-pass-agent`, so that they do not clash with another tool of the same name.

Install it, then follow the steps under "To do" at the end of the report ([details](#install)):

```bash
git clone --branch v0.2.0 https://github.com/gernottutner-net/git-credential-pass-agent.git
cd git-credential-pass-agent
./install.sh github.com gitlab.example.com
```

## Contents

- [What it does](#what-it-does)
- [Requirements](#requirements)
- [Install](#install)
  - [Add a host later](#add-a-host-later)
  - [Another name or place](#another-name-or-place)
- [Set up a repository](#set-up-a-repository)
- [Configuration](#configuration)
- [git gtn-pass-agent check](#git-gtn-pass-agent-check)
- [Using it with coding agents](#using-it-with-coding-agents)
- [Security model and limits](#security-model-and-limits)
- [Troubleshooting](#troubleshooting)
- [Compared with pass-git-helper](#compared-with-pass-git-helper)
- [Verifying a release](#verifying-a-release)
- [Development](#development)
- [Licence](#licence)

## What it does

When git needs to authenticate over HTTPS, it asks its credential helpers. This one answers with the first line of a pass entry:

- **The store is pinned** through `credential.passStore` in git config. `PASSWORD_STORE_DIR` is never consulted, so the shell that happened to start git cannot point it at the wrong store.
- **The entry is named per repository**, with `credential.passEntry`, and should be bound to its host: `credential.https://github.com.passEntry`. Entry names are never derived from the URL or the repository name.
- **Nothing is stored.** git's `store` and `erase` calls are ignored, so the helper never writes into your store, and two repositories on the same host each get their own token.
- **Failures are told apart**: no entry configured, store missing, entry missing, entry present but not decryptable (a locked GPG key, with gpg's own message), first line empty. Each goes to stderr; stdout stays empty and git moves on to its next helper or prompt.

One request, from the agent's `git push` to the token or the reason there is none. The robot is the agent, amber is this helper, grey is git and your configuration:

```mermaid
%%{init: {"theme": "base", "flowchart": {"wrappingWidth": 360}, "themeVariables": {"background": "#12100d", "primaryColor": "#1c1914", "primaryTextColor": "#e8dcc8", "primaryBorderColor": "#7a6f5d", "lineColor": "#cc8b3c", "clusterBkg": "#12100d", "clusterBorder": "#4c4438", "titleColor": "#ffb347", "edgeLabelBackground": "#12100d", "textColor": "#e8dcc8"}}}%%
flowchart TD
    AG["&nbsp;&nbsp;&nbsp;&nbsp;o&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<br>&nbsp;&nbsp;&nbsp;_|_&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<br>&nbsp;&nbsp;[o&nbsp;o]&nbsp;&nbsp;&nbsp;&nbsp;<br>&nbsp;/|_=_|\o-=<br>&nbsp;&nbsp;&nbsp;/&nbsp;\&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<br><br>a coding agent"]
    AG -- "git push" --> G["git: the remote over https<br>needs a login"]
    G -- "git credential-gtn-pass-agent get<br>protocol=https<br>host=github.com" --> H["git-credential-gtn-pass-agent"]
    C["git config<br>credential.passStore: which store<br>credential.https://github.com.passEntry: which entry<br>credential.https://github.com.passUser: username"] -- "read by" --> H
    ENV["PASSWORD_STORE_DIR in the shell:<br>never read"] -.- H
    H -- "pass show -- the entry<br>in the pinned store only" --> S["pass store<br>the entry, decrypted by gpg<br>line 1: the token<br>line 2 on: ignored"]
    S --> D{"token found?"}
    D -- yes --> OUT["stdout, to git:<br>username=x-access-token or passUser<br>password=the token"]
    OUT --> A["git authenticates to github.com,<br>the push goes through"]
    A -- "git credential-gtn-pass-agent store" --> IG["ignored:<br>the helper writes nothing<br>and caches nothing"]
    D -- no --> ERR["stderr: what is wrong, and the fix:<br>no entry configured, store missing,<br>entry missing, GPG key locked,<br>line 1 empty<br>stdout: nothing; exit 0"]
    ERR --> NX["git asks its next helper;<br>with prompts off, as for an agent,<br>the login fails"]
    NX --> RU["AGENT-RULES.md, imported in the agent's<br>CLAUDE.md: on a failed login run<br>git gtn-pass-agent check,<br>show its output to the user, stop"]
    RU -- "the agent follows its rules" --> AG2["&nbsp;&nbsp;&nbsp;&nbsp;o&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<br>&nbsp;&nbsp;&nbsp;_|_&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<br>&nbsp;&nbsp;[o&nbsp;o]&nbsp;&nbsp;&nbsp;&nbsp;<br>&nbsp;/|_=_|\o-=<br>&nbsp;&nbsp;&nbsp;/&nbsp;\&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;<br><br>the agent runs the check,<br>shows its output, stops"]

    classDef agent fill:#12100d,stroke:#ffb347,stroke-width:2px,color:#ffb347,font-family:monospace
    classDef tool fill:#2a2117,stroke:#ffb347,stroke-width:2px,color:#ffb347
    classDef you fill:#1c1914,stroke:#7a6f5d,color:#e8dcc8
    classDef done fill:#17210f,stroke:#8bd17c,stroke-width:2px,color:#8bd17c
    classDef note fill:#12100d,stroke:#4c4438,stroke-dasharray:4 3,color:#7a6f5d
    class AG,AG2 agent
    class H,D,OUT,ERR,IG tool
    class G,C,S,NX you
    class A done
    classDef info fill:#12100d,stroke:#cc8b3c,stroke-dasharray:4 3,color:#e8dcc8
    class ENV note
    class RU info
```

The design and the reasons behind each decision are in [docs/design.md](docs/design.md).

## Requirements

- Linux with bash
- git 2.34 or later
- pass 1.7 or later, with a store and the GPG key that decrypts it

Nothing beyond that is supported. The test suite also uses python3.

## Install

The whole path, once per machine and once per repository. Amber steps are done by this project's commands, grey ones by you; filled amber boxes are the files `install.sh` puts in place:

```mermaid
%%{init: {"theme": "base", "flowchart": {"wrappingWidth": 320}, "themeVariables": {"background": "#12100d", "primaryColor": "#1c1914", "primaryTextColor": "#e8dcc8", "primaryBorderColor": "#7a6f5d", "lineColor": "#cc8b3c", "clusterBkg": "#12100d", "clusterBorder": "#4c4438", "titleColor": "#ffb347", "edgeLabelBackground": "#12100d", "textColor": "#e8dcc8"}}}%%
flowchart TD
    subgraph machine["Once per machine"]
        P["a pass store and its GPG key exist"] --> CL["git clone this repository"]
        subgraph inst["./install.sh github.com"]
            direction TB
            CP["copy; installs nothing<br>if a path holds a file<br>not from this project"] --> F1["~/.local/bin/<br>git-credential-gtn-pass-agent"]
            CP --> F2["~/.local/bin/<br>git-gtn-pass-agent"]
            CP --> F3["~/.local/share/<br>git-credential-gtn-pass-agent/<br>AGENT-RULES.md"]
            F1 & F2 & F3 --> CK["check, changing nothing:<br>git ≥ 2.34<br>pass ≥ 1.7<br>PATH order<br>store and its .gpg-id<br>no storing helper<br>github.com registered<br>rules imported"]
            CK --> REP["report: ok, warn or FAIL<br>per item, then To do:<br>one numbered step per FAIL,<br>the install last;<br>exit 1 on FAIL"]
            CK -.- NO["never edits ~/.gitconfig<br>or ~/.claude/CLAUDE.md"]
        end
        CL --> inst
        inst -.- OPT["ⓘ options, see ./install.sh --help<br><br>--name NAME --prefix DIR<br>another command name or place<br><br>--check<br>report only, copies nothing<br><br>run again without options:<br>updates the install found on PATH"]
        REP --> R["run the steps under To do:<br>register the host"]
        R --> AR["optional, as the report lists:<br>import AGENT-RULES.md<br>in ~/.claude/CLAUDE.md,<br>pin the store"]
        AR --> I2{"the last step's report:<br>Nothing to do?"}
        I2 -- no --> R
    end
    subgraph repo["Once per repository"]
        direction TB
        T["create a token on the forge,<br>store it with pass insert"] --> Q{"repository<br>already cloned?"}
        Q -- yes --> E1["git config<br>credential.https://github.com.passEntry ENTRY"]
        Q -- no --> E2["git clone -c<br>credential.https://github.com.passEntry=ENTRY URL"]
        E1 --> K{"git gtn-pass-agent check:<br>all ok?"}
        E2 --> K
        K -- no --> FX["follow its fix: lines"]
        FX --> K
        K -- yes --> DONE["git push and fetch authenticate"]
    end
    I2 -- yes --> repo
    repo -.- PH["ⓘ ENTRY: the token's path in pass,<br>for example tokens/my-project<br><br>URL: the repository to clone,<br>for example<br>https://github.com/org/my-project.git"]

    classDef tool fill:#2a2117,stroke:#ffb347,stroke-width:2px,color:#ffb347
    classDef you fill:#1c1914,stroke:#7a6f5d,color:#e8dcc8
    classDef done fill:#17210f,stroke:#8bd17c,stroke-width:2px,color:#8bd17c
    classDef file fill:#cc8b3c,stroke:#ffb347,color:#12100d
    classDef note fill:#12100d,stroke:#4c4438,stroke-dasharray:4 3,color:#7a6f5d
    classDef info fill:#12100d,stroke:#cc8b3c,stroke-dasharray:4 3,color:#e8dcc8
    class CP,CK,REP,I2,K tool
    class F1,F2,F3 file
    class NO note
    class OPT,PH info
    class P,CL,R,AR,T,Q,E1,E2,FX you
    class DONE done
```

```bash
git clone --branch v0.2.0 https://github.com/gernottutner-net/git-credential-pass-agent.git
cd git-credential-pass-agent
./install.sh github.com gitlab.example.com
```

`install.sh` copies `git-credential-gtn-pass-agent` and `git-gtn-pass-agent` to `~/.local/bin` and the agent rules to `~/.local/share/git-credential-gtn-pass-agent/`. It replaces earlier copies of itself and reports the version change, but if one of those paths holds anything else (a file from another project, a symlink or a directory), it installs nothing and names the path. Then it reports, one line per item with `ok`, `warn` or `FAIL`, and ends with what to do: under "To do", one numbered step for each `FAIL` with the exact command, or "Nothing to do." Fixes for warnings come under "Optional". It exits 1 only if something failed. It never edits your configuration; it prints the commands instead. For each host you name, it lists the credential helpers git runs for `https://<host>`, from system and global config in the order git runs them. A missing registration or a storing helper is a `FAIL`; another helper running before this one, or this one registered twice, gets a warning, and so do git or pass older than the tested versions. On a terminal the report is in colour; `NO_COLOR=1` turns that off.

Register the helper once per host, not as a bare `credential.helper`, which would run it for every HTTPS remote:

```bash
git config --global credential.https://github.com.helper gtn-pass-agent
```

If your store is not `~/.password-store` itself, pin it:

```bash
git config --global credential.passStore ~/.password-store/git
```

`./install.sh --check` reports whether the installed files match the checkout, and copies nothing.

### Add a host later

A new host needs no new install, only its registration. The installed helper serves every host registered for it:

```bash
git config --global credential.https://gitlab.example.com.helper gtn-pass-agent
```

To see the helpers for each host, and the registration command for any host still missing, run the check from the checkout. It copies nothing:

```bash
./install.sh --check github.com gitlab.example.com
```

Then set up each repository on the new host as described in [Set up a repository](#set-up-a-repository). Installed under another name with `--name`, register that name instead of `gtn-pass-agent`.

### Another name or place

If `gtn-pass-agent` clashes with something on your machine, or you want the files elsewhere, give a name and a prefix:

```bash
./install.sh --name gcp --prefix /opt/gcp github.com
```

This installs `/opt/gcp/bin/git-credential-gcp`, `/opt/gcp/bin/git-gcp` and `/opt/gcp/share/git-credential-gcp/AGENT-RULES.md`. The helper is then registered as `gcp` (`credential.https://github.com.helper gcp`) and checked with `git gcp check`; every command `install.sh` prints uses that name. The name takes lowercase letters, digits and hyphens. The scripts are copied unchanged and take their names from their file names. The agent rules are copied with the name filled in, so an agent reads the exact command to run.

Later runs need no options: `install.sh` looks on PATH for an install of this project and updates the one it finds. If it finds several, or you give a name or prefix other than the one found, it installs nothing, names what it found and prints the `rm` lines that remove the old install. It never deletes anything itself. An install whose `bin` directory is not on PATH is not found; git could not run it either.

## Set up a repository

Look up the entry's name, then name it in the repository, bound to the remote's host:

```bash
PASSWORD_STORE_DIR="$(git config --type=path --get credential.passStore)" pass ls
git config credential.https://github.com.passEntry tokens/my-project
git gtn-pass-agent check
```

A fresh clone takes the entry on the command line, and keeps it in the new repository's config:

```bash
git clone -c credential.https://github.com.passEntry=tokens/my-project https://github.com/org/my-project.git
```

`.git/config` is not part of a repository's content, so every new clone needs its entry named again.

## Configuration

All keys are read through git config.

| Key | Meaning | Default |
|---|---|---|
| `credential.passStore` | path of the pass store; `~` is expanded | `~/.password-store` |
| `credential.<url>.passEntry` | entry for requests matching `<url>`, e.g. `https://github.com` | none |
| `credential.passEntry` | entry for requests to any host: bound to no host | none |
| `credential.<url>.passUser` or `credential.passUser` | username sent with the token | `x-access-token` |

A scoped key wins over a plain one. A username in git's request (from the remote URL) wins over `passUser`. Set `passUser` where a forge expects a particular username.

The configuration keys may still change before 1.0.0.

## git gtn-pass-agent check

Run inside a repository:

```bash
git gtn-pass-agent check            # remote origin
git gtn-pass-agent check upstream   # another remote
git gtn-pass-agent check --offline  # skip the authenticated dry-run push
```

```
ok    helper      /home/user/.local/bin/git-credential-gtn-pass-agent (0.2.0)
ok    remote      origin is https://github.com/org/my-project.git
ok    registered  file:/home/user/.gitconfig (credential.https://github.com.helper)
ok    helpers     no storing helper applies
ok    store       /home/user/.password-store/git (credential.passStore)
ok    entry       tokens/my-project, bound to https://github.com
ok    decrypts    username x-access-token, token 40 characters
ok    push        authenticated; dry-run push to main accepted
```

One line per item, `ok`, `warn`, `FAIL` or `--` (skipped), with a `fix:` line under anything that needs one. It exits 1 if any item fails. It checks:

- which helper git actually runs, and that it is the installed copy
- that the remote is HTTP(S); an SSH remote does not involve the helper at all
- the credential helpers that apply to the remote's URL: gtn-pass-agent registered, no storing helper, no duplicate
- the store, and the entry for the remote's host, with a warning when the entry is bound to no host
- that the entry decrypts, through the helper itself, reporting only the token's length
- authentication, with `git push --dry-run`, which changes nothing on the remote. `git ls-remote` would prove nothing on a public repository, which answers it anonymously. A token without push rights is reported as a warning, not a failure.

It never prints a token. A remote URL with a password in it fails the check and is shown redacted. Limits: a repository without commits or on a detached HEAD skips the push test, and protected branches are not detected.

## Using it with coding agents

`AGENT-RULES.md` holds seven short rules for agent sessions: on an authentication failure run `git gtn-pass-agent check`, show the output and stop; never open the store by hand; never print a token; never change the credential configuration. `install.sh` puts it in `~/.local/share/git-credential-gtn-pass-agent/`. Installed under another name with `--name`, the rules name that command, and their path follows the name and prefix. Their `Version:` line is a number of their own, raised only when the rules change; `install.sh --check` reports it when the installed copy differs.

For Claude Code, import it once in your user-level `~/.claude/CLAUDE.md`, so it applies in every project:

```
@~/.local/share/git-credential-gtn-pass-agent/AGENT-RULES.md
```

Other agents: point them at the same file.

Why this matters: a credential helper's error message decides what its reader does next. An earlier version of this helper reported a locked GPG key as a missing entry. An agent read it literally, went into the store by hand to check the entry, and a token ended up in a session transcript. The messages are precise so that the investigation ends at the helper, and `check` exists so an agent has a safe next step.

## Security model and limits

- **What an agent sees.** The helper writes the token to its stdout, and git reads it through a pipe. An agent that runs `git push` or `git fetch` gets only git's own output, and `check` reports only the token's length. TODO: no test yet asserts that the token is absent from the output of git and of `check`. This keeps the token out of the agent's way; it does not lock the agent out. The agent runs as you, with your store and your gpg-agent: `pass show <entry>`, `git credential fill` or the helper run by hand print the token in clear. Only the [agent rules](#using-it-with-coding-agents) stop that. A hard separation, such as another OS user or a gpg key that asks for confirmation on every decrypt, is outside this project. TODO: untested whether git's trace variables (`GIT_TRACE_CURL` and others) hide the token.
- **Several repositories on one host** each get their own token, with or without `credential.useHttpPath`, because the helper stores nothing. That stops being true once a storing helper (`store`, `cache`, libsecret and others) is configured for the same host: it records the token this helper handed out and can give it to another repository. Do not add one, and do not run `git credential approve`. `check` flags storing helpers for a repository's remote, `install.sh` for the hosts you name.
- **Bind entries to their host.** A plain `credential.passEntry` is offered to every registered host that asks from inside the repository: a remote on another registered host, a `git ls-remote <url>` run there, or an HTTP redirect from your remote to another registered host. A scoped `credential.https://github.com.passEntry` is offered to that host only. `-c http.followRedirects=false` also stops the redirect case. The helper does not compare the entry's path in the store with the host, so it works with any store layout.
- **Outside a repository** there is no entry and the helper answers nothing. A clone run inside a repository gets no token either: git points it at the new repository's config, which has no entry.
- **Hosts that are not registered** never reach the helper. Neither do SSH remotes.
- **Exit codes.** The helper exits 0 on every failure. git does not read a helper's exit code as a verdict; a helper with nothing to offer says nothing, and git asks the next one or prompts.
- **gpg's stderr** is captured apart from the decrypted output, so a gpg warning on a successful decrypt can never become the token.

The tests behind these statements are listed in [docs/design.md](docs/design.md#facts-established-by-testing).

## Troubleshooting

Read the helper's own line first; it names the case.

| Message | Meaning |
|---|---|
| `no credential.passEntry for <url>` | The repository names no entry for this host, or you are outside a repository. |
| `store <path> does not exist` | `credential.passStore` points nowhere. |
| `no entry <entry> in <store>` | The entry name is wrong, or the store is. If it adds "has no .gpg-id", `credential.passStore` probably points at the parent of your store. |
| `entry <entry> exists in <store> but did not decrypt` | The GPG key is locked or no pinentry can be reached. gpg's reason follows. Unlock the key from a terminal; do not `pass show` the token to test. |
| `its first line is empty` | The token belongs on line one of the entry. |
| `Invalid username or token` from the forge | The helper answered; the token itself is expired, revoked or lacks scope. |

If none of these appears, run `git gtn-pass-agent check`. To test the helper by hand without printing the token:

```bash
printf 'protocol=https\nhost=github.com\n\n' | git credential fill | sed 's/^password=.*/password=<redacted>/'
```

## Compared with pass-git-helper

[pass-git-helper](https://github.com/languitar/pass-git-helper) has been the established git helper for pass since 2015. Version 5.0.0 added host binding, https-only, request validation and `pass show --`. Both work; they put the configuration in different places.

| | git-credential-pass-agent | pass-git-helper 5.0 |
|---|---|---|
| Entry chosen by | git config, per repository, optionally per host | central mapping file, host and path patterns |
| Fresh clone | needs `-c credential.<url>.passEntry=…` | works if mapped |
| Outside a repository | answers nothing | answers if mapped |
| URL spelling | irrelevant | exact match; `.git` and case matter, wildcards can match neighbours |
| Store | pinned in git config | per mapping section, else `PASSWORD_STORE_DIR` |
| Locked key vs. missing entry | told apart in words | told apart, less precisely |
| Runtime | bash, git, pass | Python 3.11 or later, pyxdg |

Use pass-git-helper if you want one central mapping for all repositories and have Python 3.11. Use this one if you want each token named where its repository is configured, no Python, and a check command for agents. On Debian and Ubuntu, the distribution packages of pass-git-helper predate 5.0, and `pass-git-helper` on PyPI is an old 0.3; install 5.0 from its GitHub repository.

## Verifying a release

Release tags are annotated and signed with an SSH key. To verify one:

```bash
git config gpg.ssh.allowedSignersFile allowed_signers
git verify-tag v0.2.0
```

A file in the repository cannot vouch for itself: before trusting the result, compare the key in `allowed_signers` with the signing key GitHub lists for the maintainer at https://api.github.com/users/gtutner/ssh_signing_keys.

How releases are made, and the maintainer's key setup, are in [dev/releasing.md](dev/releasing.md).

## Development

```bash
tests/run.sh            # all cases
tests/run.sh check      # cases whose name contains "check"
```

The suite runs offline. Every case gets a temporary `HOME`, a stub `pass` that decrypts nothing, fake stores, a deliberately wrong `PASSWORD_STORE_DIR`, and for real git traffic local HTTP servers that hand requests to `git http-backend`. It never touches your real store, and drops your own `PATH` entries, so it does not reach an install of this project either; with one still on `PATH`, it refuses to run. Changes are recorded in [CHANGES.md](CHANGES.md).

## Licence

GPL-3.0-or-later; see [LICENSE](LICENSE).
