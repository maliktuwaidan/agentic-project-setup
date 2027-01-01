# CI and deployment flow

> From a commit to a running version. The steps to run, canary checks and rollback: `docs/DEPLOY.md`.

```mermaid
flowchart LR
  push["[fill: push or pull request]"] --> ci["[fill: CI checks]"]
  ci --> merge["[fill: merge to the default branch]"]
  merge --> gate{"[fill: gate before the deploy]"}
  gate -->|"[fill: pass]"| env["[fill: environment]"]
  gate -->|"[fill: fail]"| stop["[fill: stop]"]
```

## Pipelines

| Pipeline file | Starts on | Does | Blocks |
|---|---|---|---|
| [fill: file] | [fill: event] | [fill: jobs] | [fill: merge, deploy or nothing] |
