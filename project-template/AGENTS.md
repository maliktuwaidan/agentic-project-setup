# <Project name>

<One line: what this repo is and who uses it.>

Rules for any AI, loaded by every agent: pointers, not content. Read a pointed file only when needed.

**Read at start, if not loaded:** `.claude/rules/*.md`; `CORE.md` and `MAIN.md` in `~/.agents/agent-stack/`.

**Where:** words `GLOSSARY.md` · products `PRODUCTS.md` · brands `BRANDS.md`, `brands/<slug>/BRAND.md` · decisions `docs/adr/` · review `CODING_STANDARDS.md` · deploy `docs/DEPLOY.md` · architecture, flows, network, stack `docs/project/` · plans `docs/superpowers/` · diagrams `docs/diagrams/` · components `.agent-stack.json` · `SECURITY.md`

**Commands:** install `<cmd>` · test `<cmd>` · lint `<cmd>` · run `<cmd>` · tokens `sh scripts/build-tokens.sh`

- **PRJ-1** In: the design gate (MAIN-2.3). Do: architecture too: several products or brands touched, a shared token or component edited, a product or brand added or moved. Check: the gate line.
- **PRJ-2** In: a diagram. Do: style from `brands/<house-slug>/tokens/build/css/`, profile in `.diagram-design`; for one brand: ask once to switch the marker. Check: switched back.
