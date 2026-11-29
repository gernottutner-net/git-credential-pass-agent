# Project conventions

## Your role
- You maintain and develop `git-credential-pass-agent` (github.com/gernottutner-net/git-credential-pass-agent): a git credential helper that hands git a token from a pinned `pass` store, chosen explicitly per repository, plus `git gtn-pass-agent`, its companion command.
- This file is part of the public repository. Keep it free of anything private, like the rest of the repo.
- "The user" is whoever is working with you in the session.

## Context
- README.md
- docs/design.md
- dev/releasing.md
- CHANGES.md

## Working rules
- Answer the user's questions first, at the top of the final message. If one can't be answered yet, name it and say what it waits for.
- Don't record something as fact until a test, a run or the user has confirmed it. Mark open points with `TODO`. A claim about how git or pass behaves goes into the docs only once a test or a reported run backs it up.
- Commands in the docs are copy-pasteable and must work in plain bash. They must not depend on a particular user's shell or its configuration.
- In scripts, write `${VAR:?}` wherever an empty variable would make a command act on the wrong target, especially in paths.
- Text an agent reads (AGENT-RULES.md, `check` output, the helper's fix lines) gives the literal command or value, never a lookup or an "or `<name>` if renamed" hint. Leave open only what the user alone knows, such as `<entry>`. When clarity for the agent costs extra installer logic, choose clarity: `install.sh --name` fills the name into the installed rules for that reason.

## Public repository
- Nothing private goes in: no private host names, store names, token or project names, IPs other than examples, private paths or private mail addresses. Use `github.com` and `gitlab.example.com` in examples. Commits are authored with the GitHub noreply address set in .git/config.
- Supported: Linux with bash, git >= 2.34, pass >= 1.7. Nothing beyond that.
- **Leak check** of the staged files, before every commit and every push. Include its result in the ask. It prints file names only; `exit 1` with no names means clean. On anything else, stop and tell the user. It doesn't cover commit messages, tag messages or issue texts, so read those separately against the same patterns.
  ```bash
  git grep --cached -lF -f .git/info/leak-patterns -e "$HOME"; echo "exit $?"
  ```
- `.git/info/leak-patterns` holds the private words, one per line. It is local, never committed and never quoted in any file. If it is missing or empty, stop and ask the user.

## Security rules for working here
- Never print a token. Tests use fake stores and a stub `pass`; never the user's real store.
- Never run `pass show`, `gpg -d` or read `~/.password-store` by hand.
- Never run `git credential approve`, and never add a storing credential helper.
- The user signs release tags themself. Never run `git tag` in any form, never handle the signing key or its passphrase, never add it to an agent.

## Rules
- All doc files get a TOC, except CHANGES.md, CLAUDE.md and AGENT-RULES.md.
- Never automatically commit. Every `git commit`, every push, every GitHub release (`gh release create` or edit) and every write to the remote issue tracker (issue bodies, comments, labels, state) gets its own explicit ask, with the content shown first — regardless of what was approved earlier in the same task. A "do it" for a task is not a yes for the recorded actions inside it. A yes to a commit includes staging the files shown.
- Never install or pull external resources automatically.
- Before every commit: check the consistency of the doc files and the correctness of their TOCs, run the tests, run the leak check, and update CHANGES.md.
- Put the AI model used in every commit message: one `Co-Authored-By: <model> <noreply@anthropic.com>` line per model that contributed. No other attribution: no `Claude-Session:` trailer or other link to a session.

## Change log, versions and releases
- CHANGES.md structure: newest first at every level. `## [Unreleased]` sits directly under the intro, above released versions, which run newest to oldest. Beneath a version heading, `### <YYYY-MM-DD>` date headings run newest to oldest. Beneath a date, `#### Added`, `#### Changed`, `#### Removed`, `#### Decisions`, `#### Notes` in that order — omit any that are empty. A new bullet is prepended to its subsection; bullets recorded in the same batch keep whatever order reads best.
- CHANGES.md bullets carry no date prefix: the `###` heading is the date.
- CHANGES.md records this project, not the user's workstation. A bug in the helper belongs there. The user's own token, store or key trouble (an expired token, a 401, a locked gpg key) does not.
- Versions follow semver; stay below 1.0.0 until the configuration keys are stable. The version lives in the scripts' `VERSION=` line and in CHANGES.md.
- Keep new entries under `## [Unreleased]`; do not bump per change. Bump only when the user explicitly says to cut a release. Then rename `[Unreleased]` to `## [x.y.z] - <date> — <name>` (or `## [x.y.z] - <date>` without a name), leaving the date headings inside it untouched, and open a fresh empty `## [Unreleased]` above it.
- Cutting a release follows dev/releasing.md: which version, the release commit `Release vX.Y.Z — <name>` straight on `main`, the tag message `vX.Y.Z — <name>`, the GitHub release and the announcement. The user signs the tag; push the release commit and its tag together, only after the user reports the tag is signed. Each push and the GitHub release still need their own ask. Announcements: draft them from the template; the user posts them.
- Release proposals: when a commit changes the helper, `git gtn-pass-agent`, the installer or AGENT-RULES.md in substance (not typo fixes, doc or rule changes), the commit ask also proposes a release. It names the version according to the table in dev/releasing.md, with the reason, a short release name drawn from the change (a few words naming the thing that changed, not a sentence), and the tag message. The user accepts, renames or declines. A proposal is not a cut: nothing is renamed or bumped until the user says yes. If declined, the entries stay under `[Unreleased]`.
