# Coding standards

Read at review time by `superpowers:requesting-code-review` and `ponytail-review`. Not loaded during implementation.

Only judgment rules go here. A rule a tool can check becomes a lint rule, pre-commit hook or CI job instead (see `/retro`).

## Brand and product

1. Shared code takes the brand as input. A brand name in shared code is a finding.
2. Colors, fonts and spacing come from brand tokens. A hard-coded hex value in UI code is a finding.
3. A change that touches two brands has an ADR linked in the PR.
4. Customer-facing copy matches the brand voice in `brands/<brand>/BRAND.md`.

## General

5. Matches the patterns of the code around it.
6. Code and script files stay under 5,000 tok (checked by `scripts/check-file-size.sh`). A change to a file in `.file-size-baseline` splits it in the same PR.
7. A local gate or test wrapper (one command for all checks) runs the cheap checks (format, lint, file size) first and stops at the first failure; runs no test suite when only docs changed; records the tree hash of a passed run on a clean tree (`git rev-parse HEAD^{tree}`) so a ship of that tree skips a second run; and on a test failure prints the failing test names and the seed, not only the last lines.
8. A test with a fake (runner, client, clock) asserts what the fake did, or that it was not called, and was seen to fail on the original code, not on a draft.
9. A new CSS class name in a mockup or page was checked against the live site's CSS, so it clashes at no breakpoint.
10. A rewrite of a path or name also greps test fixtures (fake HOME, stub files) for the old value, not only the code that runs it.
11. A deploy or traffic switch flips to a new path only after that path's credentials were checked and its acceptance run passed.
12. A fix reaches everything it touches: every render site and date from its own first search, every entry path of the bug; a new test was seen to fail on the old code; a superseded PR is closed in the same step; every reviewer advisory is fixed or listed; defects the change caused are fixed, not offered to leave. A change that moves a documented number (a count, a limit) greps the old number in every doc and skill of every repo it is ported to, before the first push.
13. <add rules here only after /retro proposes them and you approve>

## Log

| Date | Rule # | Added because | Source |
|---|---|---|---|
| <YYYY-MM-DD> | <n> | <what went wrong> | <retro session or PR> |
