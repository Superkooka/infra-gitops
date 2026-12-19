# k3s

What runs on the cluster, deployed by FluxCD (Kustomize and Helm) on k3s.

- `cluster/home/`: the entry point of Flux (`flux/flux-system`, from `flux bootstrap`) and its
  top-level Kustomizations: `infrastructure`, `database-overlay`, `apps`.
- `infrastructure/`: what the apps rely on: sources, cert-manager, Traefik, Longhorn, NFS, NVIDIA,
  PostgreSQL, RustFS. `infrastructure/kustomizations/` holds one Flux Kustomization each.
- `apps/base/`: the apps; `apps/home/`: their overlay for the `home` cluster.
- `migration/`: one-off Jobs, applied by hand, never by Flux.

The host, k3s itself included, is declared in `../nix` (`hosts/og-server`).

NEED SOPS

```sh
kubectl create secret generic sops-age \
  --namespace=flux-system \
  --from-file=age.agekey=age.agekey
```
