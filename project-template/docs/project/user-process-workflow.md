# User and process workflow

> Who does what, in which order, and where the system takes over. Screens: `application-flow.md`. Background jobs: `process-workflow.md`.

```mermaid
flowchart LR
  subgraph user ["[fill: role]"]
    u1["[fill: step by a person]"]
    u2["[fill: next step by a person]"]
  end
  subgraph system ["[fill: system]"]
    p1["[fill: step by the system]"]
  end
  u1 --> p1 --> u2
```

## Roles

| Role | Goal | May do | May not do |
|---|---|---|---|
| [fill: role] | [fill: what they want] | [fill: actions] | [fill: limits] |
