# Project setup

One command adds only what the repo needs. Safe to run again: it never overwrites a file.

```bash
cd <repo>
agent-project-init --dry-run     # see what it detects
agent-project-init               # write (asks first)
```

## What it adds

| Always (any repo) | Purpose |
|---|---|
| Docs: `AGENTS.md` (the project rules, for any AI; `CLAUDE.md` is a link to it), `GLOSSARY.md`, `PRODUCTS.md`, `BRANDS.md`, `CODING_STANDARDS.md`, `SECURITY.md`, `docs/DEPLOY.md`, `brands/_template/` | Pointers and registries for the agent |
| `.github/PULL_REQUEST_TEMPLATE.md`, `.github/CODEOWNERS` (commented); Forgejo: `.forgejo/pull_request_template.md`, `.forgejo/CODEOWNERS` (path regex) | Review flow |
| `lefthook.yml` + `scripts/check-commit-msg.sh`, `scripts/check-file-size.sh` | pre-commit file size (code under 5,000 tok), Conventional Commits check; web repos: pre-push e2e |
| `.github/workflows/ci.yml` (GitHub only) | file size and component checks on pull requests and pushes. Other forges: a manual step lists the checks to add to your own CI |
| `docs/project/*.md` (11 files) + `scripts/check-docs.sh`, `.github/workflows/docs.yml` (GitHub only) | architecture, flows, CI and deployment, instances, network, integrations, processes, stack, product design, with Mermaid. A pull request is held until each is filled in, or says `Not applicable: <reason>`; `agent-forge` checks the same on every forge. Add more `.md` files there as the project needs them |
| `.github/workflows/security.yml` + `scripts/security-gate.sh` (GitHub only) | secrets, SAST, dependency advisories, workflow audit, image scan every 3 days; the gate blocks a deploy unless the last scan passed within 72 h |
| `.github/workflows/release.yml` + release-please config (GitHub only) | versions and changelog |
| `renovate.json` (GitHub only, Renovate app) | dependency and action SHA updates, 3-day wait on new releases |
| `.opengrep/rules/` | home for project SAST rules |
| `.graphifyrc` | `query_budget=1200`: smaller graph answers |
| `.file-size-baseline` (only when files are already over 5,000 tok) | those files warn and must not grow; split when changed. The kit's deny rule keeps an agent from editing or removing it, so only the owner can undo it: before the first run on an existing repo, tell the owner it may be written |
| `docs/lessons/inbox.md`, `docs/lessons/LOG.md` | lessons waiting for `/retro`, and promoted lessons |
| `.gitignore` lines | `graphify-out/`, `.worktrees`, `.env*`, `.claude/settings.local.json` |
| `.agent-stack.json` | which components are on. The agent reads it. Owner keys kept on every run: `.secrets.ci` (CI secret names for `agent-secrets ci-check`), and any key you add (an old `.sandbox` key too). |
| `.agent-stack.json` `.auto` | not written by the kit. Owner key, kept on every run: `build` and `ship` (`true`), `windows` (seconds of silence by risk: `normal` 300, `high` 900, `data` 3600) turn on the auto build (kit decision 71) |
| `.claude/settings.json` | not written by the kit (no sandbox, decision 31). An old kit `sandbox` block does nothing; `agent-project-init --drop-old-sandbox` removes it when every value in it is one the kit wrote, else it is kept and the extra values are named. |
| `.forge`, `.claude/rules/forge.md` | written by `agent-repo-access setup` (owner): forge type for a self-hosted host (no tokens), and the agent rule to use `agent-forge` for PRs and merges. `.agent-stack.json` gets `.forge`, `.merge` (`policy` auto, ask or none; `method`), `.private.deps`. Commit them. |

Running `agent-project-init` again keeps your work: it never overwrites a file, never re-creates one you deleted, keeps your keys in `.agent-stack.json` and your entries in `.claude/settings.json` and `.mcp.json`, and leaves your own git hooks alone. Turn a detected component off with `--without <name>`; it stays off.

Forge: detected once and kept in `.agent-stack.json` (`forge`): first by folder (`.forgejo/`, `.gitea/`, `.gitlab/` or `.gitlab-ci.yml`), then by the host of the remote (`github.com`, `codeberg.org` = `forgejo`, `gitlab.com`, `bitbucket.org`). No remote means `github`, any other host means `other` (no forge files). Change it with `--forge github|gitlab|forgejo|gitea|bitbucket|gerrit|other`. A switch away from GitHub never deletes files; the plan lists GitHub-only files from an earlier run.

| Component | Turns on when | Adds |
|---|---|---|
| `web` | web framework in a `package.json`, or `index.html` | Playwright + axe smoke test, `scripts/e2e-push.sh` (lefthook pre-push, only when the push has web files that did not pass here yet; the server keeps Chromium), `e2e` CI job every 3 days, Playwright MCP in `.mcp.json`, `.claude/rules/browser.md` (screenshots of the changed element only, several checks in one call) |
| `api` | an `openapi*` or `swagger*` file | `api-contract` CI job (Schemathesis, needs `STAGING_URL`) |
| `mobile` | `android/`, `ios/`, `pubspec.yaml`, React Native or Expo | `.maestro/smoke.yaml`, iOS and Android token outputs |
| `container` | a `Dockerfile` or `Containerfile` | `image` CI job (osv-scanner image scan) |
| `brands` | a folder `brands/<slug>/` (not `_template`) | Style Dictionary config per brand, `scripts/build-tokens.sh`, `tokens` CI job, `.claude/rules/brands.md` |
| `fastlane` | `--with fastlane` (needs `mobile`) | `Gemfile`, `fastlane/README.md` |
| `mobsf` | `--with mobsf` (needs `mobile`) | `docs/security/MOBSF.md` runbook |
| `context7` | `--with context7` | context7 MCP in `.mcp.json` |

## When the workflows run

GitHub only. Times are UTC; "every 3 days" is day 1, 4, 7 and so on of each month.

| Workflow | Jobs | Runs |
|---|---|---|
| `ci.yml` | `size`, `tokens` (`brands`) | pull requests, pushes to the default branch, every 3 days at 03:41, by hand |
| `ci.yml` | `api-contract` (`api`) | the same, but not on pull requests. It does nothing until the repo variable `STAGING_URL` is set |
| `ci.yml` | `e2e` (`web`) | every 3 days at 03:41, by hand |
| `docs.yml` | `project-docs` | pull requests, by hand |
| `security.yml` | `secrets`, `sast`, `deps`, `workflows`, `image` (`container`) | every 3 days at 02:17, by hand |
| `release.yml` | `release-please` | pushes to the default branch |

Renovate is no workflow: the app runs on its own schedule, as `renovate.json` allows. It opens a pull request per update.

## After the script

1. Fill in the docs: `AGENTS.md` commands, one row in `PRODUCTS.md` and `BRANDS.md`, `SECURITY.md` contact. Ask the agent `fill in the project docs from the code` for `docs/project/`: no pull request merges before that.
2. Per brand: `cp -r brands/_template brands/<slug>`, fill `BRAND.md`, then run `agent-project-init` again.
3. Do the manual steps the script prints (Renovate app, branch protection, dev dependencies).
4. Build the code graph in Claude Code: `/graphify . --no-viz`
5. Brands on: `sh scripts/build-tokens.sh`, then in Claude Code:
   `Set up the diagram-design style from brands/<slug>/tokens/build/css/ (onboarding option c) and save it as profile <slug>.`
   Then `printf 'profile: <house-slug>\n' > .diagram-design`
6. Commit everything except `graphify-out/`.

## Upkeep

| When | Do |
|---|---|
| First Dockerfile, OpenAPI file, mobile app or brand appears | Run `agent-project-init` again |
| After a gate-hit branch | Accept the `/retro` offer. Its last step deletes finished sessions and merges or removes their branches without asking; to merge by hand set `.merge.policy` to `ask` in `.agent-stack.json` |
| Monthly | Decision health check (`05-self-improvement-and-tokens.md`, part A) |
