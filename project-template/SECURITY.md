# Security policy

## Report a vulnerability

Do not open a public issue. Email `<security contact>` or use GitHub "Report a vulnerability" on this repo.
We reply within `<n>` business days.

## What runs, and when

Security scans run in `.github/workflows/security.yml` every 3 days on the default branch, not on pull requests, pushes or commits. A deploy must pass `sh scripts/security-gate.sh` first: the last scan passed and started at most 72 h ago (`docs/DEPLOY.md`).

| Check | Tool | Where |
|---|---|---|
| Secrets | gitleaks | every 3 days (full history) |
| Code (SAST) | opengrep (`p/default` + `.opengrep/rules/`) | every 3 days |
| Dependency advisories | osv-scanner | every 3 days |
| Workflow security | zizmor | every 3 days |
| Container image | osv-scanner image scan | every 3 days, when a Dockerfile exists |
| Security review | Trail of Bits `differential-review` | branch finish, on security-trigger changes |
| Deploy gate | `scripts/security-gate.sh` | first step of every deploy: blocks when the last scan failed, is older than 72 h, or never ran |

Accepted risk (decision 39): a secret or vulnerable change can merge, and deploy, up to 3 days before a scan sees it. Rotate any secret a scan finds in history.

## Accepted risks

Every ignore needs a reason and an owner. osv-scanner ignores expire in 30 days or less. A `.semgrepignore` replaces opengrep's built-in ignores: start it with opengrep's default list (`.git/`, `node_modules/`, `build/`, `dist/`, `vendor/`, `test/`, `tests/`, `*.min.js` and the rest) plus `:include .gitignore`, then compare the "Ran N rules on M files" count before and after.

| Tool | Finding | Reason | Approved by | Expires |
|---|---|---|---|---|
| | | | | |
