# Full application flow

> Every screen, command or entry point, from start to end. Who does what across roles: `user-process-workflow.md`.

```mermaid
flowchart TD
  start(["[fill: start]"]) --> s1["[fill: first screen or command]"]
  s1 --> d1{"[fill: decision]"}
  d1 -->|"[fill: yes]"| s2["[fill: next screen]"]
  d1 -->|"[fill: no]"| s3["[fill: other path]"]
  s2 --> done(["[fill: end]"])
  s3 --> done
```

## Entry points

| Entry point | Who can use it | Code path |
|---|---|---|
| [fill: route, screen or command] | [fill: role] | [fill: file] |
