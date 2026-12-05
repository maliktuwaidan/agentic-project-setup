# Brands

Index of every **Brand**. Details live in `brands/<brand-slug>/BRAND.md`.

## Registry

| Slug | Name | Role | Voice (3 words) | Token source | Diagram profile | Domains | Brand doc |
|---|---|---|---|---|---|---|---|
| `<house-slug>` | <Name> | House brand | <e.g. clear, calm, expert> | `brands/<house-slug>/tokens/src/` | `<house-slug>` | <domain> | `brands/<house-slug>/BRAND.md` |
| `<brand-slug>` | <Name> | Customer brand | <three words> | `brands/<brand-slug>/tokens/src/` | `<brand-slug>` | <domain> | `brands/<brand-slug>/BRAND.md` |

## Rules

- The diagram profile slug equals the brand slug. Profiles live in `~/.diagram-design/profiles/<slug>.md` on the server.
- Token source files (`tokens/src/*.json`, DTCG format) are the source of truth. `sh scripts/build-tokens.sh` (Style Dictionary) writes `tokens/build/` for CSS, and for iOS and Android when `mobile` is on. Code, diagrams and docs read the build output. Never copy hex values by hand.
- Shared tokens go in `tokens/src/*.json` (all platforms). Web-only tokens (for example `fontFamily`) go in `tokens/src/web/`. Use `rem` for dimensions: Style Dictionary turns `1rem` into 16px-based `pt`/`dp` on mobile.
- After adding a brand folder, run `agent-project-init` again: it adds that brand's `sd.config.json` and seed tokens.
- Adding a brand is an architecture change: it runs the grill and gets an ADR.

## Shared across brands

| Item | Path | Rule |
|---|---|---|
| Shared components | `<packages/ui>` | Take the brand as input. No brand names in code. |
| Base tokens | `<packages/tokens/base>` (optional) | Brands override; they do not fork. Add the base path to each brand's `sd.config.json` `source` list. |
