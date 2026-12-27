# Deploy

Read by `deployment-patterns` and `canary-watch`. Server names are listed for deploy reports; infra setup (networks, clusters) is out of scope here.

## Environments

| Env | Product | Server | URL | Deploy trigger | Who approves |
|---|---|---|---|---|---|
| staging | `<product-slug>` | `<server name>` | <https://staging...> | <merge to main> | <none> |
| production | `<product-slug>` | `<server name>`, `<server name>` | <https://...> | <tag v*> | <person or role> |

## Release steps

A step has an ID, `In` (when), `Do`, `Check` (proof). Go in order; a step whose Check fails stops the deploy.

- **DEP-1** In: before the release push, and again as the first deploy step. Do: `sh scripts/security-gate.sh`. It fails when the last `security.yml` scan failed, is older than 72 h, or never ran: do not deploy; run `gh workflow run security.yml`, fix any findings, then retry. The scan runs on a schedule, not on push, so a lockfile fix clears the gate only after a dispatched scan passes. Check: exit 0.
- **DEP-2** In: DEP-1 passed. Do: <build command>. Check: <build output>.
- **DEP-3** In: DEP-2 passed. Do: <deploy command or CI job name>. Check: <version on the server>.
- **DEP-4** In: DEP-3 is done. Do: run the canary checks below. Check: each row's Expect was seen, none assumed.
- **DEP-5** In: a check fails. Do: roll back (below). Check: the canary checks pass on the old version.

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

After every deploy or rollback the agent replies with one row per server involved (REPLY-6):

| Server | Env | Version | Status | Canary |
|---|---|---|---|---|
| `<server name>` | production | `<tag or commit>` | deployed / failed / rolled back / pending | pass / fail / not run |

## Rollback

| Product | How | Time to roll back |
|---|---|---|
| `<product-slug>` | <redeploy previous tag, command> | <minutes> |

## Secrets

Names only, never values: `<SECRET_NAME>` in `<secret store>`.
