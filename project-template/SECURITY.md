# Security policy

## Report a vulnerability

Do not open a public issue. Email `<security contact>` or use GitHub "Report a vulnerability" on this repo.
We reply within `<n>` business days.

## What runs on every change

| Check | Tool | Where |
|---|---|---|
| Secrets | gitleaks | pre-commit hook and CI |
| Code (SAST) | opengrep (`p/default` + `.opengrep/rules/`) | CI |
| Dependency advisories | osv-scanner | CI, weekly schedule |
| Workflow security | zizmor | CI |
| Container image | osv-scanner image scan | CI, when a Dockerfile exists |
| Security review | Trail of Bits `differential-review` | branch finish, on security-trigger changes |

## Accepted risks

Every ignore needs a reason and an owner. osv-scanner ignores expire in 30 days or less.

| Tool | Finding | Reason | Approved by | Expires |
|---|---|---|---|---|
| | | | | |
