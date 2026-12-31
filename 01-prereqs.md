# 01. Prerequisites

`install.sh --install-prereqs` installs all of these. It needs root, `sudo` or `doas` only for the distro base packages, and only when one is missing. Everything else goes to `~/.local` (no root).

| Distro family | Package manager | Tested in CI |
|---|---|---|
| Debian, Ubuntu (and derivatives: `ID_LIKE`) | apt | Debian 12 and 13, Ubuntu 24.04 (x64, arm64) and 26.04 |
| Fedora, RHEL, Rocky, Alma, Amazon Linux 2023 | dnf (yum as fallback) | Fedora latest, Rocky 9 and 10, Amazon Linux 2023 |
| openSUSE, SLES | zypper | Leap 15.6, Tumbleweed |
| Arch, Manjaro, EndeavourOS | pacman (no `-Sy`: run `pacman -Syu` first if it fails) | Arch latest |
| Alpine (musl), x86_64 only | apk | Alpine 3.22, latest |
| Other (Void, Gentoo, NixOS, ...) | none | install the base packages by hand, then run without `--install-prereqs` |

| Need | Version | Why | How `--install-prereqs` gets it |
|---|---|---|---|
| CPU | x86_64 or aarch64 (musl: x86_64 only) | pinned tool binaries; graphify tree-sitter wheels (none for musl arm64) | `uname -m` |
| RAM | 4 GB+ | Claude Code | `free -h` |
| Normal user (not root) | | Config lives in `~/.claude`; root works but warns | `id -u` is not 0 |
| git, curl, jq, bash, tar, gzip, ca-certificates | any recent | clone, downloads, settings merge, checksum checks | distro package, only if missing |
| ssh, ssh-keygen, ssh-agent | any | `agent-lessons push-key` makes the kit deploy key; `agent-secrets init` makes the secrets key; ssh-agent serves SSH keys from the store | distro package (`openssh-client`, `openssh-clients`, `openssh`, Alpine `openssh-keygen`, `openssh-client-common`) |
| python3 | 3.8+ | `agent-token-audit` | distro package; if it is older (Leap 15: 3.6), the uv Python is used |
| GitHub CLI `gh` | `2.108.0` (pinned, sha256) | superpowers opens PRs; release flow | release tarball to `~/.local/bin/gh`; `--install-prereqs` replaces an older one there |
| Node.js | 20+ (installs `24.23.0` LTS, pinned, sha256; `--install-prereqs` also moves the kit's own older Node to it) | ponytail and i-have-adhd hooks | glibc: nodejs.org tarball to `~/.local/share/agent-stack/`; musl: distro `nodejs npm` |
| uv | any | graphify CLI (its hooks run that CLI), the bridge of `agent-mcp-share` | astral.sh installer |
| Python for graphify | 3.11.5 to 3.14 | tree-sitter wheels stop at 3.14 | uv picks one or downloads it; pins uv's global default only when the default is outside the range |
| Chromium for Playwright | Playwright `1.66.0` build and the Playwright MCP `0.0.88` build, plus their Linux libraries | web repos run e2e before push (decision 40); Playwright MCP runs with `--browser chromium` (decision 41), so no Google Chrome. Required on glibc servers (decision 42): a failed download, missing libraries or a browser that does not start fail the install; `--no-chromium` (kept) only on a server with no web repos | browser: `npx playwright install chromium` and `npx -p @playwright/mcp playwright install chromium` to `~/.cache/ms-playwright` on every install and update (no root); Linux libraries: distro packages (apt, dnf, zypper, pacman). Not on musl. |
| Claude Code | 2.1.285+ | the agent (tested minimum; older: warning) | claude.ai installer (Alpine: needs `bash`, `libgcc`, `libstdc++`, installed as base packages) |
| git identity | `user.name`, `user.email` | agent commits | you |
| Outbound HTTPS | github.com, api.github.com, release-assets.githubusercontent.com, objects.githubusercontent.com, raw.githubusercontent.com, nodejs.org, pypi.org, files.pythonhosted.org, registry.npmjs.org, cdn.playwright.dev, playwright.download.prss.microsoft.com, claude.ai, downloads.claude.ai, astral.sh, semgrep.dev (opengrep `p/default` rules), plus your distro mirrors | downloads | |

## Manual install (any distro)

1. Install with your package manager: `git curl jq bash tar gzip ca-certificates python3` and the OpenSSH client (with `ssh-keygen` and `ssh-agent`). Alpine also: `libgcc libstdc++ nodejs npm`.
2. Then run the user-space part (no root):

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh
curl -fsSL https://claude.ai/install.sh | bash -s stable
~/agent-stack/install.sh     # or the curl line without --install-prereqs
```

`bootstrap.sh` checks for `node` 20+ and `gh`. Without `--install-prereqs` it does not install them: use your distro packages, or rerun with the flag (pinned tarballs, no root).

Open a new shell so `~/.local/bin` is on `PATH`.

No Bash sandbox (decision 31): bubblewrap, socat and the bwrap AppArmor profile are not needed. Servers installed before keep them; they do no harm, and you can remove them.

## Git identity and GitHub login

```bash
git config --global user.name  "<name>"
git config --global user.email "<email>"
gh auth login            # HTTPS, then: gh auth setup-git
```

## Log in to Claude Code

Pick one:

1. Run `claude` and follow the browser login (needs a Pro, Max, Team, Enterprise or Console account).
2. Set `ANTHROPIC_API_KEY` in the shell profile, then run `claude` once and approve the key.

## Before you run the script

| Check | Why | Action |
|---|---|---|
| ECC plugin installed already? | It brings 328 skills, 29 hooks and GateGuard, which blocks subagents | `claude plugin uninstall ecc@ecc` |
| mattpocock-skills plugin installed already? | Its `tdd`, `code-review`, `implement` duplicate superpowers | `claude plugin uninstall mattpocock-skills@claude-plugins-official` |
| superpowers from `claude-plugins-official`? | It auto-updates, so it is not pinned, and it would load twice | `claude plugin uninstall superpowers@claude-plugins-official` |
| Trail of Bits `static-analysis`, `gh-cli` or `semgrep-rule-creator` installed? | They overlap with opengrep and the RTK/graphify hooks | `claude plugin uninstall <name>@trailofbits` |
| A wrong `rtk` on PATH? | crates.io has a different "rtk" (Rust Type Kit) | `rtk gain` must show a savings dashboard |
