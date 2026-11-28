# Rules for agents: git credentials from git-credential-pass-agent

Version: 1

On this machine git gets repository tokens from a pass store through git-credential-pass-agent (https://github.com/gernottutner-net/git-credential-pass-agent). These rules apply in every session.

- When git authentication fails, run `git gtn-pass-agent check` in the repository and show its output to the user. Then stop: the user fixes what it reports.
- Never open the password store by hand: no `pass show` or any other `pass` command that prints an entry, no `gpg -d`, no `cat` on files under the store.
- Never print a token. If a command returns one, capture it in a variable and redact all output, e.g. `sed 's/^password=.*/password=<redacted>/'`.
- Never set or change `credential.passEntry`, `credential.passStore`, `credential.passUser`, a credential helper or `credential.useHttpPath`. Show the user the command instead.
- Never run `git credential approve`, and never add a storing credential helper (`store`, `cache`, libsecret and the like).
- Ask for credentials only from inside the repository (`git -C <repo> …`), with `GIT_TERMINAL_PROMPT=0`.
- From inside a repository, contact no host other than that repository's own remote.
