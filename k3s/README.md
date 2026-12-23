# k3s

What runs on the cluster, deployed by FluxCD (Kustomize and Helm) on k3s.

- `cluster/home/`: the entry point of Flux (`flux/flux-system`, from `flux bootstrap`) and its
  top-level Kustomizations: `infrastructure`, `database-overlay`, `apps`.
- `infrastructure/`: what the apps rely on: sources, cert-manager, Traefik, Longhorn, NFS, NVIDIA,
  PostgreSQL, RustFS. `infrastructure/kustomizations/` holds one Flux Kustomization each.
- `apps/base/`: the apps; `apps/home/`: their overlay for the `home` cluster.
- `migration/`: one-off Jobs, applied by hand, never by Flux.

The host, k3s itself included, is declared in `../nix` (`hosts/og-server`).

## Monitoring

Grafana reads the metrics of Prometheus and the logs of Loki, both kept 30 days
(`apps/base/monitoring`; what is specific to this cluster is in `apps/home/monitoring`). It runs on
og-server and falls with it: what it says about an outage comes after.

- **Metrics**: Prometheus scrapes the pods, the exporters of both hosts (`../nix/system/monitoring.nix`)
  and, through blackbox, each service as its users see it: every Ingress, unless it carries
  `prometheus.io/probe: "false"`, and the ports listed in `prometheus_values_patch.yaml`.
- **Logs**: Alloy, on the cluster for the pods and on each host for its journal, sends them to Loki.
  Loki is for finding what broke, not who did what: the info lines are dropped, then the addresses,
  names, secrets and URLs are masked (`alloy/clean.alloy`, common to all of them, and
  `alloy/pods.alloy`) before they leave the machine. A new application that writes personal data in
  its warnings needs its own rule there.
- **Problems**: `rules/problems.yaml` turns the metrics into one `problem` series for each thing to
  fix, which the Overview dashboard lists. To watch something new, add a rule there and its test in
  `rules/tests.yaml`, then `promtool test rules tests*.yaml`; the CI runs it too.
- **Dashboards**: `dashboards/*.json`, one for each question. Grafana does not save the changes made
  in it: export the JSON of the dashboard, replace the file and commit it.

The dashboards of `dashboards/public` can be read without an account. They only use the `public:*`
series (`rules/public.yaml`), which hold numbers for a whole service: keep it so, the visitors see
the labels too. `grafana-public-dashboards-job.yaml` opens them and holds their addresses, with the
account of `grafana-admin-secret`. Grafana only reads this Secret when it creates its database: a
password changed on one side has to be changed on the other. Run the job again after that, or after
losing the volume of Grafana:

```sh
kubectl -n monitoring delete job grafana-public-dashboards  # Flux creates it again
```

NEED SOPS

```sh
kubectl create secret generic sops-age \
  --namespace=flux-system \
  --from-file=age.agekey=age.agekey
```
