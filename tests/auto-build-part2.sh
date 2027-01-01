#!/usr/bin/env bash
# Part 2 of auto-build-test.sh (sourced): the window, the owner's words in every form, risk of the change.
# shellcheck shell=bash disable=SC2154,SC2034,SC2015  # variables and helpers live in auto-build-test.sh

S() { A shipper ship shop 7; }
# fresh: as if no offer was ever made; the notice is printed, not shown yet
fresh() { : > "$T/calls"; rm -f "$T/prstate"; for f in "$P"/*.jsonl; do : > "$f"; done; J="$(find "$T/state" -name shop.json)"; rm -f "${J%/*}/stopped"; jq 'del(.offer)' "$J" > "$J.t" && mv "$J.t" "$J"; O "$@"; NOTE="$(sed -n '/^SHIP PR/,/^It ships/p' <<<"$out")"; }
open_() { fresh "$@"; says "$NOTE" >> "$P/shipper.jsonl"; }   # the notice is shown
stops() { S; [ "$rc" = 4 ] && ! landed && grep -q 'Not shipped' <<<"$out" && ok "holds: $1" || no "holds: $1: ($rc) $out"; }
into() { cat >> "$P/$1.jsonl"; }

new() { (cd "$T/wt" && git switch -q --detach "$SHA" && echo "$1" > b && git add b && git commit -qm b && git push -qf origin HEAD:feat && git rev-parse HEAD); }

# ---------- window ----------
fresh; want 0 '^SHIP PR 7 [0-9a-f]{12}: shop goes to main' "offer prints the notice"
says "Offer made, I show SHIP PR 7 ${SHA:0:12} to you next" | into shipper; (sleep 2; says "**$(head -1 <<<"$NOTE")**
> $(tail -n +2 <<<"$NOTE")" | into shipper) & s=$(date +%s%3N); S; e=$(( $(date +%s%3N) - s )); wait
want 0 'landed \(no objection\)' "no objection: landed; a notice in bold or quoted counts"
[ "$e" -ge 3900 ] && ok "the window starts at the whole notice, not at a mention ($e ms)" || no "window too short: $e ms"
grep -q "^pr land 7 head=$SHA wait=0$" "$T/calls" && ok "lands exactly the offered commit, with no wait inside the land" || no "land: $(cat "$T/calls")"
S; want 1 'no open offer' "one offer lands once"
fresh; A spare ship shop 7; want 1 'session that made the offer' "another session cannot ship the offer on silence"
open_; A shipper ship shop 7 & sleep 0.7; S; want 1 'another ship process' "two ship processes: the second is refused"; wait
[ "$(grep -c '^pr land' "$T/calls")" = 1 ] && ok "one land" || no "lands: $(cat "$T/calls")"

# ---------- the owner's no ----------
open_; (sleep 1; types "wait, the price is wrong" | into shipper) & stops "typed in the window"; wait
types "ok ship it" | into shipper; stops "a loose yes"
types "ship 8" | into shipper; stops "ship of another number"
types "ship 7 please" | into shipper; stops "ship with more words"
types "Ship 7" | into shipper; O; want 4 'the owner typed ship' "a new offer is not needed after ship N"
S; want 0 'owner typed ship' "ship N lands after a hold"
again() { O; NOTE="$(sed -n '/^SHIP PR/,/^It /p' <<<"$out")"; says "$NOTE" | into shipper; }
open_; types "wrong price" | into shipper; again; want 0 'You stopped this version: the owner wrote: wrong price' "a new offer of the same version says it was stopped"
grep -q '^It waits for you: type .ship 7' <<<"$out" && ! grep -q 'It ships' <<<"$out" && ok "and has no window" || no "stopped offer: $out"
S; want 4 'waits for the owner' "silence does not ship a stopped version"; landed && no "landed" || ok "nothing landed"
N="$(git -C "$T/wt" commit-tree "$SHA^{tree}" -p "$SHA" -m empty)"; git push -q origin "$N:feat"; R normal pass "$N"; again; want 0 'You stopped this version' "an empty commit does not make it a new version"
git push -qf origin "$SHA:feat"; N="$(new z)"; R normal pass "$N"; again; want 0 'It ships' "a real change has a window"
git push -qf origin "$SHA:feat"; R normal; again; want 0 'You stopped this version' "back to the stopped version after another offer: still stopped"
types "ship 7" | into shipper; A spare ship shop 7; want 0 'owner typed ship' "after ship N another session can finish"
main_() { (cd "$T/wt" && git fetch -q origin main && git switch -q --detach origin/main && git commit -q --allow-empty -m "$1" && git push -q origin HEAD:main); }
open_; types "stop" | into shipper; stops "before a rebase"; main_ moved; git fetch -q origin main; git branch -qf main origin/main; N="$(cd "$T/wt" && git switch -q --detach origin/main && git cherry-pick "$SHA" >/dev/null 2>&1; git -C "$T/wt" rev-parse HEAD)"; git push -qf origin "$N:feat"; R normal pass "$N"; again; want 0 'You stopped this version' "a rebase makes no new version"
git push -qf origin "$SHA:feat"; R normal
open_; types "stop" | into shipper; stops "in one build"; A source init shop2 --plan x --sessions 1 a; A source claim shop2 a; A source "done" shop2 a x; A rev join shop2 --extra; A rev review shop2 "$SHA" pass --risk normal; A source offer shop2 7 --branch feat; want 0 'You stopped this version' "another build of the repo knows the stop"
open_; rec '{type:"queue-operation",operation:"enqueue"}' | into s1; again; want 0 'You stopped this version: a message that was not read' "a new offer counts a message that still waits as a stop"
S; want 4 'waits for the owner' "and does not ship on silence"
open_; rec '{type:"queue-operation",operation:"enqueue"}' | into s2; A shipper leave shop s2; want 4 'the owner wrote there' "a session with an unread message cannot be taken off"
open_; N="$(new y)"; R normal pass "$N"; types "wrong price" > "$T/say"; O; git push -qf origin "$SHA:feat"; R normal; again; want 0 'You stopped this version: the owner wrote: wrong price' "words about the old notice, written while the new one is checked, stop the old version"
open_; types "ship 7" | into shipper; O; want 4 'typed ship' "ship N of this pull request"; A shipper offer shop 8 --branch feat; want 0 '^SHIP PR 8' "the same commit as another pull request is offered anew"
fresh; types "ship 7" | into spare; A spare ship shop 7; want 4 'offer again from here' "the shipper went before it showed the notice"; NOTE=; A spare offer shop 7 --branch feat; want 0 'It ships' "an early ship N is no stop"
open_; types "stop" | into s2; A shipper leave shop s2; want 4 'the owner wrote there' "a session with the owner's no cannot be taken off"
for x in source spare rev s1 s3 old; do open_; types "stop" | into "$x"; stops "typed in session $x"; done
open_; A rev2 join shop --extra; types "stop" | into rev2; stops "typed in a session that joined during the window"
open_; types "ship 7" | into shipper; types "no wait" | into source; stops "the last word counts"
open_; jq -c '.timestamp="2999-01-01T00:00:00.000Z"' <<<"$(types stop; types 'ship 7')" | into shipper; stops "a no and a yes at the same moment"
fresh; types "ship 7" | into shipper; says "$NOTE" | into shipper; stops "ship N from before the notice was shown"
fresh; says "SHIP PR 7, more later" | into shipper; types "ship 7" | into shipper; S; want 4 'Show it again, word for word' "ship N with no whole notice: says what to do, with the lines"; grep -q '^It ships' <<<"$out" && ok "the lines are there" || no "lines: $out"
fresh; says "$(sed 's/^\(SHIP PR 7 [0-9a-f]*\):/**\1**:/; s/^Risk normal/**Risk normal**/' <<<"$NOTE")" | into shipper; S; want 0 'no objection' "a notice with bold labels counts"
open_; rec '{type:"user",message:{content:"hm"}}' | into shipper; stops "an unmarked message"
open_; rec '{type:"user",message:{content:"ship 7"}}' | into shipper; stops "an unmarked ship N approves nothing"
open_; rec '{type:"user",message:{content:"<system-reminder>x</system-reminder>\nstop"}}' | into shipper; stops "unmarked words after an app note"
open_; rec '{type:"user",message:{content:"<ide_opened_file>x</ide_opened_file> stop"}}' | into shipper; stops "unmarked words after an unknown tag"
open_; rec '{type:"user",message:{content:[{type:"tool_result",content:"x"}]},toolUseResult:{answers:{"Ship?":"No"}}}' | into source; stops "an answer in the question tool"
open_; rec '{type:"user",message:{content:[{type:"tool_result",content:"x"}]},permissionDecision:{source:"user_reject",decision:"reject"}}' | into s1; stops "a refused call"
open_; rec '{type:"attachment",attachment:{type:"queued_command",prompt:"stop",origin:{kind:"human"}}}' | into shipper; stops "sent while the agent was busy"
open_; rec '{type:"user",origin:{kind:"human"},message:{content:[{type:"image"}]}}' | into shipper; stops "a picture with no words"
open_; rec '{type:"user",message:{content:[{type:"image"}]}}' | into shipper; stops "a picture with no mark"
for k in channel voice-call unclassified coordinator; do open_; rec '{type:"user",origin:{kind:"'$k'"},message:{content:"stop"}}' | into shipper; stops "words with the mark $k"; done
open_; rec '{type:"user",origin:{kind:"human"},message:{content:[{type:"tool_result",content:"x"},{type:"text",text:"stop"}]}}' | into shipper; stops "words beside a tool result"
open_; rec '{type:"user",message:{content:[{type:"tool_result",is_error:true,content:"The tool use was rejected. the user said: stop"}]}}' | into s1; stops "a refusal told only by its text"
open_; types stop | jq -c 'del(.timestamp)' | into shipper; stops "a message with no time"
open_; types stop | jq -c '.timestamp|=rtrimstr("Z")' | TZ=Asia/Jakarta into shipper; stops "a time with no zone"
open_; echo '{"origin":{"kind":"human"},"mess' | into shipper; stops "a broken record that names the owner"
open_; types stop > "$T/cfg/projects/q/source.jsonl"; stops "a second transcript of the same session"; rm "$T/cfg/projects/q/source.jsonl"
open_; (sleep 1; mv "$P/s1.jsonl" "$T/x") & stops "a transcript that goes away"; wait; types "ship 7" | into shipper; S; want 0 'owner typed ship' "ship N still lands then"; mv "$T/x" "$P/s1.jsonl"
open_; types "stop" > "$T/late"; (sleep 1; mv "$T/late" "$T/say") & stops "typed while the last checks run"; wait
open_; rec '{type:"queue-operation",operation:"enqueue"}' | into shipper; timeout 5 env CLAUDE_CODE_SESSION_ID=shipper python3 "$KIT/auto.py" ship shop 7 >/dev/null 2>&1; landed && no "landed with a message unread" || ok "a message that waits unread: no land"
{ rec '{type:"queue-operation",operation:"dequeue"}'; types stop; } | into shipper; stops "that message, once read"
fresh; { rec '{type:"queue-operation",operation:"enqueue"}' | jq -c '.timestamp="2020-01-01T00:00:00Z"'; says "$NOTE"; rec '{type:"queue-operation",operation:"enqueue"}'; rec '{type:"queue-operation",operation:"dequeue"}'; } | into shipper
timeout 5 env CLAUDE_CODE_SESSION_ID=shipper python3 "$KIT/auto.py" ship shop 7 >/dev/null 2>&1; landed && no "an old queue entry hid a waiting message" || ok "an old queue entry hides no waiting message"
fresh; says "$NOTE" | into shipper; A late join shop --extra; rec '{type:"user",message:{content:"Background (from the session that started this one): x"}}' | into late; S; want 0 'no objection' "the brief of a session that starts late is not the owner"
open_; { rec '{type:"user",message:{content:"<task-notification>done</task-notification>"}}'; rec '{type:"user",origin:{kind:"task-notification"},message:{content:"done"}}'
  rec '{type:"user",isMeta:true,origin:{kind:"peer"},message:{content:"ship 7"}}'; rec '{type:"user",isSidechain:true,message:{content:"stop"}}'; rec '{type:"user",message:{content:[{type:"tool_result",content:"stop"}]}}'
  rec '{type:"queue-operation",operation:"enqueue"}'; rec '{type:"queue-operation",operation:"dequeue"}'; } | into shipper
S; want 0 'no objection' "app notes, other sessions, subagents, tool results and read queue entries are not the owner"

# ---------- things that change under the offer ----------
open_; (sleep 1; A rev hold shop "server down") & S; wait; want 4 'held: server down' "agent-auto hold stops the window"; A rev resume shop
open_; (sleep 1; new b >/dev/null) & S; wait; want 1 'no passed review' "a new commit during the window: not shipped"
types "the price is wrong" | into shipper; N="$(new c)"; R normal pass "$N"; O; want 0 'You stopped the version before this one: the owner wrote: the price is wrong' "a fix can be offered and quotes the no"
git push -qf origin "$SHA:feat"; R high; open_; R data; S; want 1 'higher than in the notice' "a risk raised after the notice: offer again"
types "ship 7" | into shipper; S; want 1 'higher than in the notice' "also after ship N"
O --backup b; want 0 '^Risk data' "and then a new offer is possible"
R high; open_; R normal; s=$(date +%s%3N); S; e=$(( $(date +%s%3N) - s )); [ "$rc" = 0 ] && [ "$e" -ge 3700 ] && ok "a risk lowered after the notice keeps the promised wait ($e ms)" || no "lowered: ($rc) $e ms $out"
R normal; open_; A shipper ship shop 7 > /dev/null & sleep 0.5; O >/dev/null; says "$(sed -n '/^SHIP PR/,/^It ships/p' <<<"$out")" | into shipper; wait; landed && no "the old process landed the new offer" || ok "a newer offer ends the old ship process"
A rev claim shop ui --reopen; want 0 'yours' "a done step opens again for a fix"; A rev "done" shop ui fixed; O; want 1 'by a session that built nothing' "a reviewer who then built is no reviewer"
A rev3 join shop --extra; A rev3 review shop "$SHA" pass --risk normal; R() { A rev3 review shop "${3:-$SHA}" "${2:-pass}" --risk "$1"; }
open_; echo 1 > "$T/land"; S; want 1 'land failed' "a failed land is said as failed"
touch "$T/merges"; open_; S; want 0 'landed' "a merge whose clean-up failed is a land"; rm -f "$T/merges"; echo 0 > "$T/land"

# ---------- risk ----------
B=(--backup "b1, restored")
put() { git reset -q --hard "$SHA"; mkdir -p "$(dirname "$1")"; printf '%b\n' "$2" > "$1"; git add -A; git commit -qm m; git push -qf origin feat; R normal pass "$(git rev-parse HEAD)"; fresh "${B[@]}"; }
M=priv/repo/migrations/1.exs
while IFS='|' read -r risk file line; do put "$file" "$line"; [ "$rc" = 0 ] && grep -q "^Risk $risk\b" <<<"$out" && ok "$risk: $file: $line" || no "want $risk: $file: $line ($rc) $out"; done <<EOL
normal|lib/a.ex|Repo.delete_all(x)
high|$M|def change do
high|$M|create table(:orders) do
high|$M|alter table(:orders) do
high|$M|add :deleted_at, :utc_datetime
high|$M|add :user_id, references(:users, on_delete: :delete_all)
high|$M|create index(:a, [:b], using: :gin)
high|$M|execute "CREATE EXTENSION citext"
high|$M|timestamps() # inserted_at, updated_at
high|db/a.sql|ALTER TABLE a ADD COLUMN b int;
data|$M|remove :name
data|$M|modify :price, :integer
data|$M|drop table(:orders)
data|$M|execute "UPDATE users SET plan = 1"
data|db/migrate/2.rb|User.where(x: 1).destroy_all
data|db/migrate/2.rb|t.change :price, :integer
data|db/migrate/2.rb|u.save!
data|database/migrations/3.php|\$table->integer("p")->change();
data|migrations/4.js|t.integer("p").alter()
data|app/migrations/5.py|migrations.RunPython(fill)
data|db/a.sql|DELETE, FROM users;
data|db/a.sql|ALTER TABLE a ALTER price TYPE int;
data|db/a.sql|ALTER TABLE a CHANGE COLUMN price cost INT;
data|sql/drop a.sql|DROP TABLE a;
data|sql/drop é.sql|DROP TABLE a;
high|prisma/schema.prisma|model A {}
high|db/changelog/1.xml|<addColumn/>
data|db/changelog/1.xml|<dropColumn/>
EOL
put db/b.sql 'DROP TABLE a;'; echo '*.sql binary' > .gitattributes; git add -A; git commit -qm x; git push -q origin feat; R normal pass "$(git rev-parse HEAD)"; fresh "${B[@]}"; want 0 '^Risk data' "a file marked binary is read too"
put prisma/schema.prisma "model A {}"; echo x > z.txt; git add -A; git commit -qm z; git push -qf origin feat; R normal pass "$(git rev-parse HEAD)"; fresh; want 0 '^Risk high' "a file after a new schema file is no drop"
git switch -q main; mkdir -p db prisma; printf 'model A {\n  id Int\n  name String\n}\n' > prisma/schema.prisma; mkdir -p "$(dirname "$M")"; echo 'drop table(:a)' > "$M"; git add -A; git commit -qm base; git push -q origin main
git switch -qC feat; sed -i '/name/d' prisma/schema.prisma; git commit -qam "less"; git push -qf origin feat; R normal pass "$(git rev-parse HEAD)"; fresh "${B[@]}"; want 0 '^Risk data: prisma/schema.prisma: name String' "a line that leaves the schema file is a drop"
git reset -q --hard main; git mv "$M" lib.exs; git commit -qm mv; git push -qf origin feat; R normal pass "$(git rev-parse HEAD)"; fresh "${B[@]}"; want 0 '^Risk high' "a migration moved out of its folder"
git reset -q --hard main; printf 'caf\xe9\n' > data.csv; git add -A; git commit -qm l1; git push -qf origin feat; R normal pass "$(git rev-parse HEAD)"; fresh; want 0 '^Risk normal' "a file that is no UTF-8"
R data pass "$(git rev-parse HEAD)"; fresh; want 1 'restore it once as a test' "a data change without a tested backup is not offered"
waits() { # waits <risk> <ms>: silence ships after at least that long
  local s e; R "$1" pass "$(git rev-parse HEAD)"; open_ "${B[@]}"; s=$(date +%s%3N); S; e=$(( $(date +%s%3N) - s ))
  [ "$rc" = 0 ] && landed && [ "$e" -ge "$2" ] && ok "risk $1 waits its own time ($e ms)" || no "risk $1: ($rc) $e ms $out"
}
waits normal 1700; waits high 3700; waits data 5700; grep -q 'Backup: b1, restored' <<<"$NOTE" && ok "the notice names the backup" || no "backup: $NOTE"
H="$(git rev-parse HEAD)"; cfg '{"auto":{"ship":true}}'
R normal pass "$H"; fresh; want 0 'ships as soon as this message is shown' "default: no wait"
says "$NOTE" | into shipper; s=$(date +%s%3N); S; e=$(( $(date +%s%3N) - s )); [ "$rc" = 0 ] && landed && [ "$e" -lt 3000 ] && ok "risk normal ships at once ($e ms)" || no "no wait: ($rc) $e ms $out"
fresh; (sleep 1; landed && echo early > "$T/early"; says "$NOTE" | into shipper) & S; wait; [ "$rc" = 0 ] && [ ! -e "$T/early" ] && ok "no wait: still not before the notice is shown" || no "before the notice: ($rc) $out"
fresh; types "stop" | into s1; says "$NOTE" | into shipper; stops "no wait: a word written before the notice was shown"
fresh; says "$NOTE" | into shipper; types "stop" > "$T/say"; stops "no wait: a word written while the last checks run"
fresh; rec '{type:"queue-operation",operation:"enqueue"}' | into s1; says "$NOTE" | into shipper; (sleep 2; types "stop" | into s1) & stops "no wait: a message that waits unread is waited for"; wait
fresh; types "stop" | into shipper; O; S; want 4 'waits for the owner' "no wait: a stopped version waits for ship N"
R high pass "$H"; fresh; want 0 'ships 15 min after' "default 15 min"
R data pass "$H"; fresh "${B[@]}"; want 0 'ships 30 min after' "default 30 min"
