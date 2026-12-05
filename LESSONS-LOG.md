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
