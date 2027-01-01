# Project architecture

> The parts of the system, what each one owns, and where its code is. How a request moves: `architecture-flow.md`. Why it is built so: `docs/adr/`.

```mermaid
flowchart LR
  user["[fill: user]"] --> app["[fill: app or entry point]"]
  app --> svc["[fill: service]"]
  svc --> db[("[fill: data store]")]
```

## Parts

| Part | Owns | Code path | Talks to |
|---|---|---|---|
| [fill: part] | [fill: its one job] | [fill: folder] | [fill: other parts] |

## Limits that must stay true

- [fill: a rule that a change must not break, such as "only the API writes to the database"]
