# Network diagram

> Zones, open ports and who may connect to what. Role names only: no IP addresses, private host names or secrets.

```mermaid
flowchart LR
  net(("[fill: internet]")) -->|"[fill: 443 HTTPS]"| edge["[fill: proxy or CDN]"]
  subgraph private ["[fill: private zone]"]
    app["[fill: app]"] -->|"[fill: port, protocol]"| db[("[fill: database]")]
  end
  edge -->|"[fill: port, protocol]"| app
```

## Allowed connections

| From | To | Port and protocol | Protected by |
|---|---|---|---|
| [fill: zone or part] | [fill: zone or part] | [fill: port] | [fill: TLS, firewall, token] |
