# infra-gitops

- [`k3s/`](k3s/README.md): the cluster, deployed by FluxCD + Helm on k3s.
- [`nix/`](nix/README.md): NixOS of the servers, og-server (the node of the cluster) and
  og-sentinel.
- [`dns/`](dns/README.md): the DNS zones, synced to Cloudflare by octoDNS.
