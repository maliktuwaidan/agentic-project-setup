# Stack lessons inbox

Lessons from servers, waiting for triage. They arrive on `lessons/<host>-<date>` branches made by `agent-lessons stack-sync`.
Format: the `lesson` skill. After triage, apply the fix in the kit and move the entry to `LESSONS-LOG.md`.

<!-- entries below -->
- 2026-12-06 | correction | `install.sh --install-prereqs`, `UPGRADE.md`
  What: A server agent on Rocky Linux 10 skipped `--install-prereqs` because it thought the flag was Debian only, and installed bubblewrap and socat with dnf by hand.
  Rule: `--install-prereqs` uses the distro package manager (apt, dnf, zypper, pacman, apk); say so where the flag is offered.
- 2026-12-06 | gotcha | distro CI
  What: A production server runs Rocky Linux 10.2, but CI tested only Rocky 9.
  Rule: Add a CI job for every distro major version that a real server runs.
- 2026-12-06 | gotcha | `agent-project-init`, repos on Forgejo
  What: In repos with Forgejo CI and GitHub Actions off, init added GitHub-only files: `.github/workflows/release.yml`, `renovate.json`, `release-please-*`, `.github/CODEOWNERS`, `.github/PULL_REQUEST_TEMPLATE.md`.
  Rule: Detect the forge (remote host, `.forgejo/` folder) and skip or adapt GitHub-only components; record the choice in `.agent-stack.json`.
- 2026-12-06 | gotcha | `agent-project-init`, `.claude/settings.json` merge
  What: The sandbox merge also rewrote the layout of the repo's existing hook entries (about 35 changed lines for a small addition).
  Rule: The merge must leave existing entries byte for byte and only add; test with a hand-formatted settings file.
