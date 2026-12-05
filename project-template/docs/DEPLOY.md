# Deploy

Read by `deployment-patterns` and `canary-watch`. Infra (servers, networks, clusters) is out of scope here.

## Environments

| Env | Product | URL | Deploy trigger | Who approves |
|---|---|---|---|---|
| staging | `<product-slug>` | <https://staging...> | <merge to main> | <none> |
| production | `<product-slug>` | <https://...> | <tag v*> | <person or role> |

## Release steps

1. <build command>
2. <deploy command or CI job name>
3. Run canary checks (below).
4. If a check fails: roll back (below).

## Canary checks (canary-watch)

| Product | URL or endpoint | Expect | Max wait |
|---|---|---|---|
| `<product-slug>` | `<https://.../health>` | HTTP 200, body has `<text>` | <5 min> |
| `<product-slug>` | `<https://.../>` | no console errors, main asset loads | <5 min> |

## Rollback

| Product | How | Time to roll back |
|---|---|---|
| `<product-slug>` | <redeploy previous tag, command> | <minutes> |

## Secrets

Names only, never values: `<SECRET_NAME>` in `<secret store>`.
