# Products

Source of truth for which **Product** belongs to which **Brand**. Terms: see `GLOSSARY.md`.

## Registry

| Slug | Name | Brand | Product line | Status | Owner | Code path | URLs | Glossary context |
|---|---|---|---|---|---|---|---|---|
| `<product-slug>` | <Name> | `<brand-slug>` | <line or none> | <idea, build, live, sunset> | <person or team> | `<apps/... or packages/...>` | <prod, staging> | <root or path to its GLOSSARY.md> |

## Rules

- Slugs are lowercase, digits and hyphens. Never rename a slug: add a new row and mark the old one `sunset`.
- One product has one brand. A product sold under two brands is two products.
- Status `sunset` keeps the row for history. Remove the code, not the row.
- When a product gets its own words, add `GLOSSARY-MAP.md` at the root and give the product its own `GLOSSARY.md` (domain-modeling multi-context layout).

## Per product notes (optional, short)

### `<product-slug>`

- Who it is for: <one line>
- Main job it does: <one line>
- Depends on: <other products or shared packages>
