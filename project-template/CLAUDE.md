# <Project name>

<One line: what this repo is and who uses it.>

Project rules only, loaded by every agent: keep it short, pointers not content. Read a pointed file only when the task needs it.

**Where:** words `GLOSSARY.md` · products `PRODUCTS.md` · brands `BRANDS.md`, `brands/<slug>/BRAND.md` · decisions `docs/adr/` · review rules `CODING_STANDARDS.md` · deploy `docs/DEPLOY.md` · plans `docs/superpowers/` · diagrams `docs/diagrams/` · components `.agent-stack.json` · security `SECURITY.md`

**Commands:** install `<cmd>` · test `<cmd>` · lint `<cmd>` · run `<cmd>` · tokens `sh scripts/build-tokens.sh`

**Extra gate triggers (count as architecture):** touches more than one product or brand · edits shared tokens or a shared component used by several brands · adds a product or brand · moves a product to another brand.

**Brand rules:**
- Customer copy follows `brands/<slug>/BRAND.md` voice. Reply-style rules do not apply to it.
- Never mix tokens, logos or copy between brands. A product's brand comes from `PRODUCTS.md`; if missing, ask.
- Shared code takes the brand as input, never hard-codes it.

**Diagrams:** style source `brands/<house-slug>/tokens/build/css/`; default profile in `.diagram-design`. For a one-brand diagram, ask once to switch the marker, then switch back.
