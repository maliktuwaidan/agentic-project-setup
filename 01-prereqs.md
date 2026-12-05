# 01. Prerequisites

`./bootstrap.sh --install-prereqs` installs all of these on Debian or Ubuntu. On other distros, install them by hand first.

| Need | Version | Why | Check |
|---|---|---|---|
| Linux | Ubuntu 20.04+, Debian 10+, Alpine 3.19+ | Claude Code support | `cat /etc/os-release` |
| RAM | 4 GB+ | Claude Code | `free -h` |
| Normal user (not root) | | Config lives in `~/.claude` | `id -u` is not 0 |
| git | any recent | clone pinned skills | `git --version` |
| curl, jq, sha256sum | any | installers, settings merge, checksum checks | `jq --version` |
| ssh-keygen (openssh-client) | any | `agent-lessons push-key` makes the kit deploy key | `command -v ssh-keygen` |
| bubblewrap, socat | any | Claude Code Bash sandbox on Linux (bootstrap turns it on and requires it) | `bwrap --ro-bind / / --dev /dev --unshare-net true` |
| age | 1.0+ | `agent-secrets init` makes the age key for the secrets store | `age-keygen --version` |
| GitHub CLI `gh` | any recent, logged in | superpowers opens PRs; release flow | `gh auth status` |
| git identity | `user.name`, `user.email` | agent commits | `git config --global -l` |
| CPU | x86_64 or aarch64 | pinned tool binaries | `uname -m` |
| Node.js | 20+ (script installs 22) | ponytail and i-have-adhd hooks | `node -v` |
| uv | any | graphify CLI and its plugin hooks (uvx) | `uv --version` |
| Python | 3.11.5 to 3.14 | graphify (uv can fetch it) | `uv python list` |
| Claude Code | 2.1.285+ | the agent; sandbox settings need this version | `claude --version` |
| Outbound HTTPS | github.com, objects.githubusercontent.com, raw.githubusercontent.com, cli.github.com, pypi.org, registry.npmjs.org, claude.ai, astral.sh, deb.nodesource.com, semgrep.dev (opengrep `p/default` rules) | downloads | |

## Manual install (Debian/Ubuntu)

```bash
sudo apt-get update && sudo apt-get install -y git curl jq ca-certificates gnupg bubblewrap socat age
# GitHub CLI (official apt repo)
sudo mkdir -p -m 755 /etc/apt/keyrings
curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
sudo apt-get update && sudo apt-get install -y gh
curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash - && sudo apt-get install -y nodejs
curl -LsSf https://astral.sh/uv/install.sh | sh
curl -fsSL https://claude.ai/install.sh | bash -s stable
```

Open a new shell so `~/.local/bin` is on `PATH`.

Ubuntu 23.10 and later can block bubblewrap with AppArmor. If `bwrap --ro-bind / / --dev /dev --unshare-net true` fails, `--install-prereqs` adds this profile (from the Claude Code sandboxing docs), or add it by hand:

```bash
sudo tee /etc/apparmor.d/bwrap > /dev/null <<'EOF'
abi <abi/4.0>,
include <tunables/global>

profile bwrap /usr/bin/bwrap flags=(unconfined) {
  userns,
  include if exists <local/bwrap>
}
EOF
sudo systemctl reload apparmor
```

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
