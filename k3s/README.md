# k3s

What runs on the cluster, deployed by FluxCD (Kustomize and Helm) on k3s.

- `cluster/home/`: the entry point of Flux (`flux/flux-system`, from `flux bootstrap`) and its
  top-level Kustomizations: `infrastructure`, `database-overlay`, and one for each namespace of the
  apps, in `apps/`, with only the dependencies it needs.
- `infrastructure/`: what the apps rely on: sources, cert-manager, Traefik, Longhorn, NVIDIA,
  PostgreSQL, RustFS. `infrastructure/kustomizations/` holds one Flux Kustomization each.
- `apps/<namespace>/<app>/`: the apps, one directory each, with everything it needs: workload, Ingress,
  volumes, database, secrets.

The host, k3s itself included, is declared in `../nix` (`hosts/og-server`).

There is one cluster, so one layer: a manifest says what runs, with no overlay to read next to it. A
patch is only for a second instance of the same thing (`apps/forge/forgejo-runner/nix-runner-wow-addons`,
`apps/forge/forgejo-runner/personal-runner/buildkit`).

To add an app: its directory, a `kustomization.yaml` that lists its files, and its name in the
`kustomization.yaml` of its namespace. A new namespace also needs its Flux Kustomization in
`cluster/home/apps/`. Files are named after what they hold: `deployment.yaml`,
`helm-release.yaml`, `ingress.yaml`, `volume.yaml`, `databaseclaim.yaml`, `*-secret.yaml` (SOPS).

SOPS encrypts only the values of a Secret (`.sops.yaml`), so its name and its keys can be read in the
repository. Change it with `sops edit`, even for the readable part: the checksum covers the whole file.

Before a merge, the CI renders what Flux would deploy with
[flate](https://github.com/home-operations/flate) and validates it. On a pull request, it comments what
changes in the cluster. To render it here:
`flate test -p k3s/cluster/home --supply .forgejo/flate-supply.yaml`.

### Data

Two settings decide what happens to the data. `prune` is for what leaves the repository: Flux deletes
it, so every PersistentVolume, PersistentVolumeClaim, Namespace, DatabaseClaim and PostgresInstance
carries:

```yaml
annotations:
  kustomize.toolkit.fluxcd.io/prune: disabled
```

The reclaim policy is for a claim deleted from the cluster, by hand or by Helm. It comes from the
StorageClass, when the volume is created:

- `longhorn`, the default, keeps the data (`Retain`).
- `longhorn-ephemeral` deletes it (`Delete`): for what can be lost, such as logs and caches.

RustFS has no class: its PersistentVolume, in `infrastructure/rustfs/volume.yaml`, is a directory of the
RAID, kept too.

Removing data for good is then done by hand, once it is out of the repository: `kubectl delete` the
claim, then its PersistentVolume, then delete the volume in Longhorn, which holds the space until then.

The claims of the Helm charts do not carry the annotation. Those of Grafana and Prometheus are deleted
with their HelmRelease; those of Loki and PostgreSQL, made by a StatefulSet, stay.

Longhorn makes a snapshot each night and a backup each week, in RustFS, thus on the RAID. A volume that
can be lost opts out with the label `recurring-job-group.longhorn.io/no-backup`. On a new cluster, RustFS
has to run before a restore. To move the backups elsewhere, change the target in
`infrastructure/longhorn/helm-release.yaml` and the key in `infrastructure/longhorn-config`: Longhorn does
not encrypt them.

## Monitoring

Grafana reads the metrics of Prometheus and the logs of Loki, both kept 30 days
(`apps/monitoring`, where the paths below start). It runs on og-server and falls with it: what it says
about an outage comes after.

- **Metrics**: Prometheus scrapes the pods, the exporters of both hosts (`../nix/system/monitoring.nix`)
  and, through blackbox, each service as its users see it: every Ingress, unless it carries
  `prometheus.io/probe: "false"`, and the ports listed in `prometheus/helm-release.yaml`.
- **Logs**: Alloy, on the cluster for the pods and on each host for its journal, sends them to Loki.
  Loki is for finding what broke, not who did what: the info lines are dropped, then the addresses,
  names, secrets and URLs are masked (`alloy/clean.alloy`, common to all of them, and
  `alloy/pods.alloy`) before they leave the machine. A new application that writes personal data in
  its warnings needs its own rule there.
- **Problems**: `prometheus/rules/problems.yaml` turns the metrics into one `problem` series for each
  thing to fix, which the Overview dashboard lists. To watch something new, add a rule there and its
  test in `tests.yaml`, next to it, then `promtool test rules tests*.yaml`; the CI runs it too.
- **Dashboards**: `grafana/dashboards/*.json`, one for each question. Grafana does not save the changes
  made in it: export the JSON of the dashboard, replace the file and commit it.

The dashboards of `grafana/dashboards/public` can be read without an account. They only use the
`public:*` series (`prometheus/rules/public.yaml`), which hold numbers for a whole service: keep it so,
the visitors see the labels too. `grafana/public-dashboards-job.yaml` opens them and holds their addresses, with the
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
