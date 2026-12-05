# Stack lessons log

Promoted stack lessons. Each one now lives where it acts (script, template, rule or check).

| Date | Type | Area | Rule | Promoted to |
|---|---|---|---|---|
| 2026-12-04 | gotcha | ECC GateGuard + superpowers subagents | Hooks that deny the first edit of each file stall subagent-driven development. | bootstrap refuses `ecc@ecc`; only 2 ECC skills copied |
| 2026-12-04 | gotcha | mattpocock `grill-with-docs` | It has `disable-model-invocation: true`, so the agent cannot call it. Call `grilling` + `domain-modeling`. | `MAIN.md` section 2 |
| 2026-12-05 | gotcha | `.gitignore`, superpowers worktrees | `git check-ignore -q .worktrees` fails on `.worktrees/` before the folder exists, so superpowers adds a commit. Write `.worktrees` (no slash). | `agent-project-init`; `04-verify.md` C4 |
| 2026-12-05 | gotcha | `bootstrap.sh` | `cmd \| grep -q` under `pipefail` fails at random (SIGPIPE). Capture output, then grep. | `tool_is()`, `add_plugin()` |
| 2026-12-05 | gotcha | opengrep releases | `v2.0.0` and `v2.1.0` tags have no binaries. Check the asset URL returns 200 before bumping a pin. | pin `1.33.1`; comment in `bootstrap.sh` |
| 2026-12-05 | gotcha | Playwright MCP | A persistent browser profile serves one client; parallel subagents collide. | `--isolated` in generated `.mcp.json` |
| 2026-12-05 | gotcha | Claude Code deny rules | A leading `VAR=value` is stripped before matching, so `LEFTHOOK=0 git commit` can pass a deny rule. | CI `secrets` job as backstop; `06-components.md` C14 |
| 2026-12-05 | gotcha | osv-scanner | Exit code 128 means "no lockfiles", not a failure. | `ci.yml` deps job |
| 2026-12-05 | decision | GitHub Actions supply chain | Trivy action tags were hijacked (Mar 2026). Pin actions by commit SHA and tool binaries by sha256. | `ci.yml`, `release.yml`, Renovate `pinGitHubActionDigests` |
| 2026-12-05 | gotcha | release-please | PRs opened with `GITHUB_TOKEN` do not trigger CI. | `06-components.md` C11 (merge by hand or use an App token) |
| 2026-12-05 | gotcha | Style Dictionary 5 | Dimensions in `px` become rem x 16 on iOS/Android. Use `rem`. Swift `className` goes in file `options`. `fontFamily` breaks Swift: keep web-only tokens in `src/web/`. | seed tokens; `sd.config.json` + `sd.mobile.config.json` |
| 2026-12-05 | decision | token use | `CLAUDE.md` loads in every subagent (not Explore/Plan): keep a small core, inject main rules by SessionStart hook. | `03-CLAUDE.md` + `MAIN.md`; `agent-token-audit` budgets |
| 2026-12-05 | decision | ponytail vs graphify | ponytail's code map repeats graphify (~400 to 600 tok per session). | `PONYTAIL_MAP=0`; audit check |
| 2026-12-05 | decision | i-have-adhd | The full skill costs ~1,900 tok per start; compact rules in `MAIN.md` keep the behavior. | `ADHD_MODE=compact` |
| 2026-12-05 | gotcha | Forgejo pull mirror | A mirror syncs only on the `update_mirrors` cron tick (every 10m), so the worst lag is about 20m. An existing repo cannot be turned into a pull mirror: delete it and migrate again. | `mirror-sync.yml` calls the `mirror-sync` API; `README.md` repo table |
| 2026-12-05 | gotcha | Forgejo web upload | Upload drops the exec bit and takes at most 5 files per commit. | scripts tracked as `100755` in git; no `chmod` step |
| 2026-12-05 | gotcha | `curl \| bash` installers | stdin is the pipe, so prompts get no input. Re-attach `/dev/tty` before running steps that prompt. | `install.sh` |
| 2026-12-05 | decision | SSH to GitHub | Take GitHub host keys from the HTTPS `meta` API instead of trusting the first connect. One deploy key per server, push over SSH, fetch over HTTPS. | `agent-lessons push-key`, `check-push` |
| 2026-12-05 | decision | public kit repo | Commit as `maliktuwaidan@users.noreply.github.com` so no personal email lands in public history. | runbook; commit author |
| 2026-12-05 | gotcha | icm-architect vs design gate | Building a workspace touches more than 3 files, so the gate starts grilling, and icm-architect then runs its own interview: two interviews. Its step 1 counts as the gate interview. | `MAIN.md` section 2.8; `06-components.md` C15 |
| 2026-12-05 | gotcha | ICM `@AGENTS.md` pointer vs `agent-token-audit` | ICM turns `CLAUDE.md` into `@AGENTS.md`; the audit fails any `@import` over 2,000 chars and counts it in the PROJECT budget. In kit repos keep `CLAUDE.md` as the entry plus one routing row. | `MAIN.md` section 2.8; `04-verify.md` C11 |
| 2026-12-05 | gotcha | Claude Code sandbox `excludedCommands` + RTK | The RTK hook rewrites `git ...` to `rtk git ...`, so an exclusion for `git push *` alone keeps the rewritten call sandboxed. List both forms. | `bootstrap.sh` `SANDBOX_ADD` |
| 2026-12-05 | gotcha | Claude Code permission paths | In user settings `Edit(/x)` anchors at `~/.claude/x`, not the project. Use `**/x` or `~/x`. | `bootstrap.sh` `PERM_DENY` |
| 2026-12-05 | gotcha | Claude Code sandbox on Linux | `denyWrite` takes only exact paths or a trailing `/**`, and a path that does not exist has no effect. Edit deny rules with other globs do not reach the sandbox. | `agent-project-init` writes exact project paths, creates `settings.local.json` |
| 2026-12-05 | gotcha | Excluded (unsandboxed) commands | They can read any file: `git diff --no-index`, `gh api -F x=@file`, a symlink in the repo. Exclude only what needs it and check file arguments. | `agent-guard` |
| 2026-12-05 | decision | Agent secrets | Values reach only the child process (`agent-secrets run`), per-secret command allowlist, no `get_secret`-style tool that returns values to the model. | `secrets.sh`, `02-install.md` decision 20 |
| 2026-12-05 | gotcha | fnox releases | No checksum file is published; the sha256 pin comes from the release assets. Verify a bump with `gh attestation verify` (releases are attested). | `bootstrap.sh` `FNOX_V` comment |
