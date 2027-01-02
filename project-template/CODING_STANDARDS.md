# Coding standards

Read at review time by `superpowers:requesting-code-review` and `ponytail-review`. Not loaded during implementation.

A step has ID, `In` (when), `Do`, `Check` (what reviewer looks at); a finding names ID. Only judgment rules go here. A rule a tool can check becomes lint rule, pre-commit hook or CI job instead (see `/retro`).

## Brand and product

- **STD-1** In: shared code. Do: it takes brand as input. Check: no brand name in it.
- **STD-2** In: UI code. Do: colors, fonts and spacing come from brand tokens. Check: no hard-coded hex value.
- **STD-3** In: a change that touches two brands. Do: link an ADR in PR. Check: the link.
- **STD-4** In: customer-facing copy. Do: match brand voice. Check: `brands/<brand>/BRAND.md`.

## General

- **STD-5** In: any code. Do: match patterns of code around it. Check: neighbouring files.
- **STD-6** In: a code or script file. Do: keep it under 5,000 tok; a change to file in `.file-size-baseline` splits it in same PR. Check: `scripts/check-file-size.sh`.
- **STD-7** In: a local gate or test wrapper (one command for all checks). Do: run cheap checks (format, lint, file size) first and stop at first failure; run no test suite when only docs changed; record tree hash of passed run on clean tree (`git rev-parse HEAD^{tree}`) so ship of that tree skips a second run. Check: a test failure prints failing test names and seed, not only last lines.
- **STD-8** In: a test with fake (runner, client, clock). Do: assert what fake did, or that it was not called. Check: it was seen to fail on original code, not on draft.
- **STD-9** In: a new CSS class name in mockup or page. Do: check it against live site's CSS. Check: it clashes at no breakpoint.
- **STD-10** In: a rewrite of path or name. Do: also grep test fixtures (fake HOME, stub files) for old value, not only code that runs it. Check: no hit left.
- **STD-11** In: a deploy or traffic switch to new path. Do: flip only after that path's credentials were checked and its acceptance run passed. Check: both results.
- **STD-12** In: a fix. Do: reach everything it touches: every render site and date from its own first search, every entry path of bug; close a superseded PR in same step; fix or list every reviewer advisory; fix defects change caused, never offer to leave them. A change that moves a documented number (a count, a limit): grep old number in every doc and skill of every repo it is ported to, before first push. Check: a new test was seen to fail on old code.
- **STD-13** In: a new package, library or imported component. Do: reuse what repo has; one version, imported through one place, no wrapper for a single user. Check: lockfile has no second version, and nothing else in repo does same job.
- **STD-14** In: a caller that filters a tool's output. Do: test caller's output, not only tool's. Check: lines operator needs reach caller's output.
- **STD-15** In: a test for open security finding. Do: check visible result (status, stored row, blocked or not), never a function or page fix may remove. Check: it fails before fix and passes after it.
- **STD-16** <add rules here only after /retro proposes them and you approve>

## Log

| Date | Rule # | Added because | Source |
|---|---|---|---|
| <YYYY-MM-DD> | <n> | <what went wrong> | <retro session or PR> |
