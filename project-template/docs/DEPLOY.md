# Deploy

Read by `deployment-patterns` and `canary-watch`. Server names are listed for deploy reports; infra setup (networks, clusters) is out of scope here.

## Environments

| Env | Product | Server | URL | Deploy trigger | Who approves |
|---|---|---|---|---|---|
| staging | `<product-slug>` | `<server name>` | <https://staging...> | <merge to main> | <none> |
| production | `<product-slug>` | `<server name>`, `<server name>` | <https://...> | <tag v*> | <person or role> |

## Release steps

1. Security gate: `sh scripts/security-gate.sh`. It fails when the last `security.yml` scan failed, is older than 72 h, or never ran. Fail: do not deploy; run `gh workflow run security.yml`, fix any findings, then retry. Run it before the release push too: the scan runs on a schedule, not on push, so a lockfile fix clears the gate only after a dispatched scan passes.
2. <build command>
3. <deploy command or CI job name>
4. Run canary checks (below).
5. If a check fails: roll back (below).

In a GitHub Actions deploy job, run the gate first:

```yaml
    permissions:
      contents: read
      actions: read # the gate reads security.yml runs
    steps:
      - uses: actions/checkout@<sha> # same pin as ci.yml
        with:
          persist-credentials: false
      - name: Security gate (scan passed in the last 72 h)
        env:
          GH_TOKEN: ${{ github.token }}
        run: sh scripts/security-gate.sh "${{ github.event.repository.default_branch }}"
```

## Canary checks (canary-watch)

| Product | URL or endpoint | Expect | Max wait |
|---|---|---|---|
| `<product-slug>` | `<https://.../health>` | HTTP 200, body has `<text>` | <5 min> |
| `<product-slug>` | `<https://.../>` | no console errors, main asset loads | <5 min> |

## Deploy report

After every deploy or rollback the agent replies with one row per server involved (MAIN.md reply rule 4):

| Server | Env | Version | Status | Canary |
|---|---|---|---|---|
| `<server name>` | production | `<tag or commit>` | deployed / failed / rolled back / pending | pass / fail / not run |

## Rollback

| Product | How | Time to roll back |
|---|---|---|
| `<product-slug>` | <redeploy previous tag, command> | <minutes> |

## Secrets

Names only, never values: `<SECRET_NAME>` in `<secret store>`.
