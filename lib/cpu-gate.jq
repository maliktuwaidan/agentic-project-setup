# cpu-gate.jq: reads the hook event for cpu-gate.sh (installed beside it as agent-cpu-gate.jq). Five lines out: event, tool,
# transcript path, "1" = only look, stop, cheap read and note commands (try: a jq with no regex says no), program name for
# the hold log or "-".
# view: the words the shell would see: no redirects to /dev/null, no quotes (a special character in them is !), a new line
# as ";", a plain $NAME or ${NAME} as ^ (in no command word, so it passes only as an argument). What is left of a comment,
# an open quote, a quoted new line, $, a redirect or {a,b} queues. \u0027 is a single quote. (?<!x)x*: no quadratic rescan.
# An assigned value is one plain word: no option, blank or glob (F=-r; grep $F).
# A word that is or may become an option through a variable is unknown (grep -$A, ${D}r, an empty $X before -r): queues.
# name: allow list, a later command must not change with it (PATH, IFS, LD_*, GIT_*, PAGER; zsh ties path to PATH). env: read only
def name: "(?:[A-Z]{1,2}[0-9]?|(?![a-z]*path)[a-z][a-z0-9]*|OUT|DIR|LOG|FILE|REPO|ROOT|BASE|SRC|REL|BIN|APP|PID|TMP|URL|SHA|TAG|RUN|VER)";
def env: "(?:HOME|PWD|OLDPWD|PATH|USER|TMPDIR|(?:CLAUDE|XDG)_\\w+)";
def var: "\\$(?:(?:" + name + "|" + env + ")(?!\\w)|\\{(?:" + name + "|" + env + ")\\})";
# a digit is part of the redirect only as a word of its own: ps2>/dev/null runs ps2
def fd: "(?:(?<![^\\s;&|()])[0-9]|&)?";
def note: ">>? ?(?:" + var + "(?=/))?[\\w/.~+-]+\\.(?:md|txt|log)";
# A note (cat >> f.md <<EOF) becomes echo, its text goes: only the first <, only plain characters before it, up to the first
# line that is the end word; without quotes around that word no $, ` or \ in the text. echo x >> f.md: \u0001, see cheap.
# \A: ^ also matches after a new line. Over 500 quotes, $, \ and ; together: queues, each costs a regex.
def view: sub("\\A(?<a>(?:[^<>\u0027\"\\\\`#(){}]*[\\s;&|])?)cat " + note
      + " ?<<(?:\u0027(?<q>\\w+)\u0027\\n(?:.*\\n)*?\\k<q>|(?<w>\\w+)\\n(?:[^$`\\\\\\n]*\\n)*?\\k<w>)(?=\\n|$)"; .a + "echo")
  | (if ([explode[] | select(. == 34 or . == 36 or . == 39 or . == 59 or . == 92)] | length) > 500 then "#" else . end)
  | gsub(fd + ">>? *(?:/dev/null|&1)(?=[\\s;&|]|$)"; " ") | gsub(note + "(?=[\\s;&|]|$)"; " \u0001 ")
  | gsub("\\\\(?<e>[^\\n])|\u0027(?<s>[^\u0027\\n]*)\u0027|\"(?<d>(?:[^\"$`\\\\\\n]|\\\\[^\\n]|" + var + ")*)\"|(?<v>" + var + ")";
      (.v // "") + (.e // "") + (.s // "" | split("$") | join("!")) + (.d // "")
      | gsub("(?<v>" + var + ")|[^\\w/.,:=+@%-]"; if (.v // "") != "" then "^" else "!" end))
  | gsub("(?<![;\\s])[;\\s]*\\n\\s*"; "; ") | gsub("[ \\t]+"; " ") | gsub("^ | $"; "");
# allow list, options too: git grep -O runs a program, uniq a b and ss -D write, printf %n sets a name, %99999999d has no
# end; git grep: 3 words before -- (each may be a revision, one more scan); git fetch: names only, ext::cmd runs cmd
def args: "( [^ -][^ ]*)*$";
# a file written from what is read may grow without end (cut f.log >> f.log): only echo and printf write
def cheap: sub("^rtk (bypass )?(?!test )"; "") | (test("&|/dev(/|\\s|$)") | not) and (test("^(?!echo |printf ).*\u0001") | not)
  and ((test(" (-[^ ]*\\^|\\^+-)") | not) or test("^(echo |(head|tail) -[nc]?\\^( [^ -][^ ]*)*$)")) and (
  test("^(agent-cpu-gate status|ps|free|uptime|nproc|pgrep|kill|pkill|top -b[a-z0-9]*|cat|head|tail|cut|wc|date|stat|cd|true|echo|test|\\[|jq(?!.*[*?]))( |$)")   # jq reads about 90 MB per CPU second: no file glob
  or test("^" + name + "=(?!-)[\\w/.,:=+@%~-]*$")
  or test("^gh (pr|issue|run|release|repo|workflow|label|cache|variable|secret|gist|project|ruleset) (view|list|checks)(?!.* (-[a-zA-Z0-9]*w|--w(eb|atch)))( |$)")
  or test("^sed -n [0-9]+(,([0-9]+|!))?p" + args)
  or test("^grep(?!.* (-[a-zA-Z0-9]*[rRd]|--[rd]))( |$)") or test("^ls(?!.* (-[a-zA-Z0-9]*R|--rec))( |$)")
  or test("^sort( -[bdfghkMnrsuVzt0-9,.:_!]+| [0-9,.]+)*$")
  or test("^(tr( -[cCdst]+)*|uniq( -[cdiu]+)*$|which( -a)?|command -v|df( -[hiPT]+)*|ss( -[46aHlnpstux]+)*"
    + "|diff( -([bBiNqsuwy]+|U ?[0-9]+))*|cp( -[finpuv]+)*)" + args)
  or test("^printf (?!-)([^ %^]|%[0-9.-]{0,4}[bcdfqsuxX%])+( |$)")
  or test("^git( -C [^ ]+| --no-pager)* ((status|rev-parse)( |$)"
    + "|(diff|show|log(?!.* (--(stat|short|num|name|cached|staged|check)|-U)))"
    + "( (--(stat|shortstat|numstat|name-only|name-status|cached|staged|check)|-U[0-9]+"
    + "|-n|-n?[0-9]+|--(oneline|no-merges|decorate|no-color)?|--(format|pretty|date)=[^ ]*|[^ -][^ ]*))*$"
    + "|branch( -a| -r| -vv?| --(all|remotes|show-current)| --(list|merged|no-merged|contains)( [^ -][^ ]*)*)*$"
    + "|(fetch|ls-remote)( (-[qp]|--(quiet|prune|heads|tags)))*( \\w[\\w/.+-]*)*$"
    + "|remote( -v)?$|worktree list( --porcelain| -v)*$"
    + "|(grep( -[chHiIlLnoqvwEFP]+| -[ABCm] ?[0-9]+| -e [^ -][^ ]*)*( [^ -][^ ]*){0,3}( --|$)|ls-files( -[cdmstz]+)*( --)?"
    + "|rev-list( --left-right)? --count|ls-tree( -r| --name-only)*|merge-base( --(is-ancestor|all))*|check-ignore( -[qv]+)*)" + args + ")"));
(.tool_input.command // "" | if type == "string" then gsub("^\\s+|(?<!\\s)\\s+$"; "") else "" end) as $c
| (try (($c | length) > 0 and ($c | length) <= 4000
        and ($c | view | (test("[`$()<>{\\\\\"\u0027#]") | not) and ([splits(" *(\\|\\||&&|;|\\|) *")] | unique - [""]
          | length <= 60 and all(cheap)))) catch false) as $p   # 60 different parts: each costs up to 12 regexes
| [.hook_event_name // "", .tool_name // "", .transcript_path // "", (if $p then "1" else "" end),
   (first($c | capture("^(rtk\\s+)?([\\w./~-]*/)?(?<w>[a-z][a-z0-9_.-]{0,30})(\\s|$)").w) // "-")] | join("\n")
