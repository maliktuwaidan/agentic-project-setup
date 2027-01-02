# Architecture flow

> How one request or event moves through parts of `architecture.md`, with errors. What user sees: `application-flow.md`.

```mermaid
sequenceDiagram
  participant C as [fill: client]
  participant A as [fill: API]
  participant D as [fill: data store]
  C->>A: [fill: request]
  A->>D: [fill: read or write]
  D-->>A: [fill: result]
  A-->>C: [fill: response]
```

## When a step fails

| Step | Failure | What system does |
|---|---|---|
| [fill: step] | [fill: failure] | [fill: retry, error, queue] |
