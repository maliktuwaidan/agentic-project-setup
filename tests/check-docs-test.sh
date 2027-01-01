#!/usr/bin/env bash
# Usage: tests/check-docs-test.sh <kit dir>
# Decision 74: scripts/check-docs.sh holds a merge while a project doc is missing or not filled in; agent-project-init brings
# the docs, the check and docs.yml, also to a repo prepared earlier (temp repos, temp HOME)
set -uo pipefail
[ -n "${1:-}" ] || { echo "usage: bash $0 <kit dir>" >&2; exit 2; }
KIT="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home"
export HOME="$T/home" AGENT_TEMPLATE="$KIT/project-template"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0
ok() { echo "PASS $*"; }; no() { echo "FAIL $*"; fails=1; }
R="$T/repo"; D="$R/docs/project"
init() { (cd "$R" && bash "$KIT/project-init.sh" --yes "$@" > "$T/out" 2>&1); }
chk() { out="$(cd "$R" && sh scripts/check-docs.sh "$@" 2>&1)"; rc=$?; }
fill() { sed -i -E 's/\[fill: ?([^]]*)\]/\1/g' "$D"/*.md; }
fails_with() { # fails_with <text> <name>: exit 1, and the text is in the output
  chk; [ "$rc" = 1 ] && grep -qF -- "$1" <<<"$out" && ok "$2" || no "$2 (rc=$rc): $out"
}
back() { git -C "$R" checkout -q -- docs; }

mkdir -p "$R"; git -C "$R" init -q; git -C "$R" remote add origin https://github.com/o/r.git; init
[ "$(find "$D" -name '*.md' | wc -l)" = 11 ] && ok "a new repo gets the 11 docs" || no "docs: $(ls "$D")"
grep -q 'sh scripts/check-docs.sh' "$R/.github/workflows/docs.yml" && grep -q '^  pull_request:' "$R/.github/workflows/docs.yml" && ok "docs.yml runs the check on pull requests" || no "docs.yml"
grep -q 'Fill in docs/project/ (11 of 11 not done)' "$T/out" && ok "init says what is left" || no "init step: $(grep -i docs/project "$T/out")"
grep -q 'docs/project/' "$R/AGENTS.md" && ok "AGENTS.md points to the docs" || no "pointer"
chk; [ "$rc" = 1 ] && [ "$(grep -c 'still hold \[fill' <<<"$out")" = 11 ] && ok "templates as they come: all 11 fail" || no "templates rc=$rc: $out"
fill; chk; [ "$rc" = 0 ] && grep -q '11 project docs, all filled in' <<<"$out" && ok "all filled in: passes" || no "filled rc=$rc: $out"
git -C "$R" add -A; git -C "$R" commit -qm x

rm "$D/network-diagram.md"; fails_with 'docs/project/network-diagram.md: missing' "a missing doc fails"; back
: > "$D/technology-stack.md"; fails_with 'technology-stack.md: empty' "an empty doc fails"; back
printf '# T\n\n> note\n\n<!-- a\nb\nc -->\n\n| a |\n|---|\n' > "$D/technology-stack.md"; fails_with 'technology-stack.md: empty' "headings, notes, comments and a table head are not content"; back
sed -i '/^```mermaid$/,/^```$/d' "$D/architecture.md"; fails_with 'architecture.md: no mermaid diagram' "a picture topic with no diagram fails"; back
printf '# A\n\n```mermaid\nflowchart LR\n%%%% later\n```\n\na\nb\nc\n' > "$D/architecture.md"; fails_with 'no mermaid diagram' "a diagram with only its type line fails"; back
printf '# A\n\na\nb\nc\n```mermaid\nflowchart LR\n  a --> b\n' > "$D/architecture.md"; fails_with 'a code block is not closed' "an open code block fails"; back
echo 'Port [fill: port]' >> "$D/network-diagram.md"; fails_with '1 line(s) still hold [fill' "one left-over placeholder fails"; back
printf '# N\r\n\r\nNot applicable: a command line tool with no network use.\r\n' > "$D/network-diagram.md"; chk; [ "$rc" = 0 ] && ok "not applicable with a reason passes (CRLF too)" || no "na: $out"; back
printf '# N\n\nNot applicable: none\n' > "$D/network-diagram.md"; fails_with 'needs a reason' "not applicable with no real reason fails"; back
printf '# S\n\nNot applicable: this project has no stack at all.\n' > "$D/technology-stack.md"; fails_with 'every project has this topic' "the stack always applies"; back
mkdir -p "$D/more"; printf '# Data model\n\n[fill: entities]\n' > "$D/more/data model.md"; fails_with 'docs/project/more/data model.md: 1 line(s)' "an added doc is held to the same rule"
printf '# Data model\n\na\nb\nc\n' > "$D/more/data model.md"; chk; [ "$rc" = 0 ] && grep -q '12 project docs' <<<"$out" && ok "an added doc that is filled in passes" || no "added: $out"
rm -r "$D/more"

# --ref: a commit, not the working tree
git -C "$R" switch -qc bad; git -C "$R" rm -q docs/project/integration-diagram.md; git -C "$R" commit -qm bad; git -C "$R" switch -q -
chk --ref bad; [ "$rc" = 1 ] && grep -q 'integration-diagram.md: missing' <<<"$out" && grep -q '1 of 11' <<<"$out" && ok "--ref sees the commit" || no "--ref bad rc=$rc: $out"
: > "$D/architecture.md"; chk --ref HEAD; [ "$rc" = 0 ] && ok "--ref ignores the working tree" || no "--ref HEAD: $out"; back
chk --ref nosuch; [ "$rc" = 2 ] && ok "--ref with no such commit: exit 2" || no "--ref nosuch rc=$rc"
out="$(cd "$R/docs" && sh ../scripts/check-docs.sh 2>&1)" && ok "works from a subfolder" || no "subfolder: $out"

# a repo prepared before decision 74: own ci.yml and AGENTS.md stay, the docs and the workflow arrive
rm -rf "$D" "$R/.github/workflows/docs.yml" "$R/scripts/check-docs.sh"; echo '# own' > "$R/AGENTS.md"; echo 'name: own' > "$R/.github/workflows/ci.yml"
jq '.files |= map(select(test("docs/project|docs.yml|check-docs") | not))' "$R/.agent-stack.json" > "$T/a" && mv "$T/a" "$R/.agent-stack.json"
init; [ -f "$R/.github/workflows/docs.yml" ] && [ -f "$D/architecture.md" ] && [ "$(cat "$R/.github/workflows/ci.yml")" = 'name: own' ] && ok "earlier repo: docs and docs.yml arrive, ci.yml kept" || no "earlier repo"
grep -q 'AGENTS.md: add one pointer' "$T/out" && ok "earlier repo: pointer step" || no "pointer step"
fill; (cd "$R" && init); ! grep -q 'Fill in docs/project/' "$T/out" && grep -q 'kept' "$T/out" && ok "filled in: no step left, no doc overwritten" || no "re-run step"
chk; [ "$rc" = 0 ] && ok "filled docs survive a re-run" || no "re-run: $out"
init --forge forgejo; grep -q "'sh scripts/check-docs.sh'; on a schedule" "$T/out" && ok "other forge: the CI step names the check" || no "forgejo step"
exit "$fails"
