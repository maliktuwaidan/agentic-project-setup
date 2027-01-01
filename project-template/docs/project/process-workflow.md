# Process workflow

> Work that runs by itself: jobs, queues, schedules, state changes. Steps done by people: `user-process-workflow.md`.

```mermaid
stateDiagram-v2
  state "[fill: first state]" as s1
  state "[fill: next state]" as s2
  state "[fill: failed]" as s3
  [*] --> s1
  s1 --> s2: [fill: event]
  s1 --> s3: [fill: error]
  s2 --> [*]
```

## Processes

| Process | Starts on | Does | Safe to run twice | Code path |
|---|---|---|---|---|
| [fill: job] | [fill: event or schedule] | [fill: result] | [fill: yes or no] | [fill: file] |
