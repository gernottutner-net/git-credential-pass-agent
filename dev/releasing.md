# Releasing

When this project gets a new version, which number it gets, and how a release is made: the signed tag, the push, the GitHub release and the announcement. Users install by cloning a tag and running `install.sh`, so the tag is the release.

---

## Contents

- [What a tag means](#what-a-tag-means)
- [Which version](#which-version)
- [How to release](#how-to-release)
- [The release-signing key](#the-release-signing-key)
- [GitHub releases](#github-releases)
- [Announcing](#announcing)

---

## What a tag means

A tag `vX.Y.Z` is a promise: this commit passed the full test suite, the maintainer signed it, and it can be pinned.

- **A pushed tag is never moved or deleted.** Whoever pinned it must keep getting exactly that code, and a signature over a moved tag would vouch for something else. A broken release is fixed by a new tag, never by moving the old one. Before the push, a tag may still be redone.
- **Not every commit on `main` is tagged.** `main` is what comes next. Changes collect under `[Unreleased]` in CHANGES.md until a release is due.

## Which version

Semver, below 1.0.0 until the configuration keys are stable.

| Change | Version | Examples |
|---|---|---|
| A bug fix, with no change to configuration keys or to behaviour a user would notice | **patch**, 0.1.**1** | a message that names the wrong store; `install.sh` misreporting PATH order |
| A new feature or configuration key, a behaviour change, or anything that breaks an existing setup (below 1.0, breaking changes are minor too). Behaviour includes the helper's messages and `check`'s output, which people and agents act on. | **minor**, 0.**2**.0 | `git gtn-pass-agent setup`; a renamed configuration key; a new `check` item |
| A change to `AGENT-RULES.md` | **minor**: it changes what every agent session is told | a new rule |
| A fix for an agent rule that was wrong or unsafe | **patch**, released at once | a rule that let an agent print a token |
| Docs only | **none**: they wait on `main` for the next release | a new explanation; a fixed typo |
| Docs that fix something misleading about installing or about security | **patch** | a wrong install line; a wrong claim about what the helper protects |
| Configuration keys stable, and compatibility promised from then on | **1.0.0** | |

When `[Unreleased]` holds changes of several kinds, the highest one decides.

A release is due when `[Unreleased]` holds a fix or a change a user would want, not when a certain amount has collected. Fixes for something broken or insecure are released at once.

## How to release

1. The changes are in CHANGES.md under `[Unreleased]`.
2. `tests/run.sh` passes in full, with no case skipped (python3 present), and the leak check from `.claude/CLAUDE.md` is clean.
3. The new version is in the `VERSION=` line of `git-credential-gtn-pass-agent` and `git-gtn-pass-agent`, and in the README: the `git clone --branch vX.Y.Z` line under "Install" and the `git verify-tag` example under "Verifying a release".
   `AGENT-RULES.md` has a version of its own, an integer in its `Version:` line: raised by one when the rules' text changed since the previous tag (`git diff v<previous> -- AGENT-RULES.md`), left alone otherwise.
4. CHANGES.md: `[Unreleased]` becomes `## [x.y.z] - <date> — <name>`, under a fresh empty `[Unreleased]`.
5. One commit on `main`, subject `Release vX.Y.Z — <name>`. Without a name, the bare version in the heading, the subject and the tag message.
6. The maintainer signs the tag, by hand in their own terminal, never through an agent:
   ```bash
   git tag -s vX.Y.Z -m "vX.Y.Z — <name>"
   git verify-tag vX.Y.Z
   ```
7. `main` and the tag pushed together: `git push origin main vX.Y.Z`.
8. The GitHub release created from the tag the same day ([below](#github-releases)).
9. If `docs/social-preview.png` changed, it is uploaded again under Settings → General → Social preview.
10. The release announced on Mastodon and X, by hand, once the GitHub release is up ([Announcing](#announcing)).

## The release-signing key

One personal SSH key signs the release tags of all the maintainer's projects. It is separate from the login key. Set up once, in your own terminal, because the passphrase is typed there:

```bash
# The key's file: any path you choose, the same for all your projects.
key=~/.ssh/id_ed25519_release_signing

# 1. The key. -C is a label, public once the key is in allowed_signers
#    (without it ssh-keygen writes user@host); -a 100 makes every guess
#    at the passphrase costlier.
ssh-keygen -t ed25519 -a 100 -C "release signing" -f "${key:?}"

# 2. Register the .pub file on GitHub as a Signing Key:
#    Settings → SSH and GPG keys → New SSH key → Key type: Signing Key.
#    Its fingerprint is then public outside this repository.
cat "${key:?}.pub"

# 3. In the repository: signing format and key, for tags only.
#    No commit.gpgsign, no tag.gpgsign: each release is signed explicitly.
git config gpg.format ssh
git config user.signingkey "${key:?}.pub"

# 4. allowed_signers, committed: the commit address, namespaces="git"
#    and the public key, one line.
printf '%s namespaces="git" %s\n' "$(git config user.email)" "$(cat "${key:?}.pub")" >> allowed_signers
git config gpg.ssh.allowedSignersFile allowed_signers
```

Keep the key out of the ssh-agent, or add it only briefly (`ssh-add -t 300 "${key:?}"`, with `key` set as above), so agent sessions cannot sign.

## GitHub releases

- **One GitHub release per tag, always.** The Releases page is where people look first, and watching a repository for releases notifies only on releases, not on tags.
- **Title** `vX.Y.Z — <name>`, the same as the tag message.
- **Notes**, short: what changed for a user, anything that needs action (for example "set `credential.passStore` before installing"), the install lines pinned to the tag, and a link to CHANGES.md at the tag. Links point at `blob/vX.Y.Z/…`; relative links do not resolve in release notes.
  ```bash
  git clone --branch vX.Y.Z https://github.com/gernottutner-net/git-credential-pass-agent.git
  cd git-credential-pass-agent && git verify-tag vX.Y.Z && ./install.sh github.com
  ```
- **0.x releases are not marked as pre-release.** Semver below 1.0 already says the interface may change, and on GitHub a pre-release is never the latest. Pre-release is for a real release candidate only, such as `v0.2.0-rc.1`, tested by others before the release.
- **"Set as the latest release"** for every regular release.
- **No build artefacts attached.** The project is installed from a signed tag; an attached archive would be an unsigned second way in.

## Announcing

- **By hand, from the template below.** A post takes two minutes and can say what is interesting about this release; an automated "vX.Y.Z released" cannot. An agent may draft it; the maintainer posts it.
- **"Release Announcement:" first**, alone on its line and followed by an empty line, so the post says at once what it is.
- **Then the title, the name and the version, and what changed.** The README title "A Git Credential Helper for My Agents", the project name with the version and the release name, then one or two concrete points a user would care about, from the release notes.
- **Link the repository, not the release page.** The repository page carries the social preview as its `og:image`, from which Mastodon and X build the link card; a release page carries GitHub's generated release card instead. The version is in the post's first lines, and the README's install line is pinned to the tag.
- **Hashtags, the same set on both:** `#Git #pass #AgenticCoding #InfoSec`. On Mastodon, with no algorithm, they are how a post is found. CamelCase for words joined together, so screen readers say them right.
- **X: the link in the first reply**, not in the post, which is widely reported to get less reach with an outside link.
- **X: 280 characters**, a link counts as 23. On X the points shrink to one short sentence, so the full set of hashtags fits.
- **The social preview as an image, with alt text**, only where a post has no link card: `docs/social-preview.png`, with the alt text "A Git Credential Helper for My Agents".

Mastodon:

```text
Release Announcement:

A Git Credential Helper for My Agents — git-credential-pass-agent vX.Y.Z, <name>. <the headline change, in one line>.

- <point 1>
- <point 2>

https://github.com/gernottutner-net/git-credential-pass-agent

#Git #pass #AgenticCoding #InfoSec
```

X, and the link as the first reply:

```text
Release Announcement:

A Git Credential Helper for My Agents — git-credential-pass-agent vX.Y.Z, <name>. <one short sentence>.

#Git #pass #AgenticCoding #InfoSec
```

Without a release name, `git-credential-pass-agent vX.Y.Z.` ends the title line.
