# Integration diagram

> Every system outside this repo that it calls or that calls it.

```mermaid
flowchart LR
  app["[fill: this project]"] -->|"[fill: API call]"| ext1["[fill: external system]"]
  ext2["[fill: external system]"] -->|"[fill: webhook]"| app
```

## Integrations

| System | Direction | Protocol and contract | Login method | When it is down |
|---|---|---|---|---|
| [fill: system] | [fill: in or out] | [fill: REST, queue, file; link to the contract] | [fill: method and secret NAME, never the value] | [fill: what still works] |
