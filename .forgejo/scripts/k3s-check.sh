#!/usr/bin/env nix
#! nix shell --inputs-from ../../nix nixpkgs#jq nixpkgs#kubeconform nixpkgs#kubernetes-helm nixpkgs#kustomize nixpkgs#yq-go --command bash
# shellcheck shell=bash
# Checks what Flux would deploy from k3s/, without a cluster nor a secret:
#   - builds every Flux Kustomization, from the entry point of the cluster;
#   - renders every HelmRelease, with the chart and the version it asks for;
#   - validates the result against the schemas of the Kubernetes version of og-server, and of the CRDs
#     that these same manifests and charts install. An unknown field is an error: Kubernetes drops it
#     without a word.
# SOPS encrypts only the values of the Secrets (.sops.yaml): the rest is checked like any manifest.
#
# Usage: k3s-check.sh
#   WORK: where to write the builds, the charts and the schemas (a temporary directory by default)
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
entry=k3s/cluster/home/flux/flux-system
if [ -z "${WORK:-}" ]; then
  WORK=$(mktemp -d)
  trap 'rm -rf "$WORK"' EXIT
fi
mkdir -p "$WORK"/{builds,charts,schemas}
# What a previous run left would be taken for the current manifests. Only its files: WORK can be anywhere.
rm -f "$WORK/rendered" "$WORK"/builds/*.yaml "$WORK"/charts/*.{yaml,log} "$WORK"/schemas/*.json

failed=0
error() {
  printf '::error::%s\n' "$*" >&2
  failed=1
}

# --- Flux Kustomizations ---

# build NAME PATH, as Flux does: it lets a kustomization.yaml read files above its directory.
build() {
  if ! kustomize build --load-restrictor LoadRestrictionsNone "$2" \
    | yq 'del(.sops)' > "$WORK/builds/$1.yaml"; then
    error "$1: $2 does not build"
  fi
}

# "name path" of each Flux Kustomization of a build
kustomizations() {
  yq -N 'select(.apiVersion == "kustomize.toolkit.fluxcd.io/*" and .kind == "Kustomization")
    | .metadata.name + " " + .spec.path' "$1"
}

echo "Building the Flux Kustomizations"
build flux-system "$entry"
queue=(flux-system)
while [ "${#queue[@]}" -gt 0 ]; do
  parent=${queue[0]}
  queue=("${queue[@]:1}")
  while read -r name path; do
    # flux-system holds itself
    if [ -e "$WORK/builds/$name.yaml" ]; then continue; fi
    build "$name" "$path"
    queue+=("$name")
  done < <(kustomizations "$WORK/builds/$parent.yaml")
done

for namespace in k3s/apps/*/; do
  if [ ! -e "$WORK/builds/$(basename "$namespace").yaml" ]; then
    error "$namespace: no Flux Kustomization deploys it, see k3s/cluster/home/apps"
  fi
done

yq ea -o json -I 0 '[.]' "$WORK"/builds/*.yaml > "$WORK/objects.json"

while read -r missing; do
  error "$missing"
done < <(jq -r '
  map(select(.kind == "Kustomization")) | map(.metadata.name) as $names
  | .[] | "\(.metadata.name): depends on \(.spec.dependsOn[]?.name | select(IN($names[]) | not)), which does not exist"' \
  "$WORK/objects.json")

# --- Helm charts ---

# The k3s of og-server, and the CRDs of the Traefik it ships
k3s=$(nix eval --raw ./nix#nixosConfigurations.og-server.config.services.k3s.package.version)
kubernetes=${k3s%%+*}
minor=${kubernetes%.*}
traefik_crds=$(nix eval --raw --inputs-from ./nix nixpkgs#path --apply "path:
  (import (path + \"/pkgs/applications/networking/cluster/k3s/${minor/./_}/chart-versions.nix\")).traefik-crd.url")

# render RELEASE, a HelmRelease in JSON
render() {
  local release=$1 name namespace source kind chart from configmap values path args=()
  name=$(jq -r '.spec.releaseName // .metadata.name' <<< "$release")
  namespace=$(jq -r '.metadata.namespace' <<< "$release")

  source=$(jq -c --argjson release "$release" '
    ($release.spec.chartRef // $release.spec.chart.spec.sourceRef) as $ref
    | .[] | select(.kind == $ref.kind and .metadata.name == $ref.name)' "$WORK/objects.json")
  kind=$(jq -r '.kind // empty' <<< "$source")
  case $kind in
    OCIRepository) chart=$(jq -r '.spec | .url + ":" + .ref.tag + "@" + .ref.digest' <<< "$source") ;;
    HelmRepository)
      chart=$(jq -r '.spec.chart.spec.chart' <<< "$release")
      args+=(--repo "$(jq -r '.spec.url' <<< "$source")" --version "$(jq -r '.spec.chart.spec.version' <<< "$release")")
      ;;
    *) echo "unknown source" >&2; return 1 ;;
  esac

  # valuesFrom comes before values, as in Flux. The values of the Secrets are out of reach.
  while read -r from; do
    configmap=$(jq -c --argjson from "$from" --arg namespace "$namespace" '.[] | select(.kind == "ConfigMap"
      and .metadata.name == $from.name and .metadata.namespace == $namespace)' "$WORK/objects.json")
    if [ -z "$configmap" ]; then
      # `optional` excuses a missing ConfigMap, not a missing key, as in Flux.
      if jq -e '.optional' <<< "$from" > /dev/null; then continue; fi
      jq -r --arg namespace "$namespace" '"valuesFrom: no ConfigMap \(.name) in \($namespace)"' <<< "$from" >&2
      return 1
    fi
    values=$(mktemp -p "$WORK" values.XXXXXX)
    if ! jq -er --argjson from "$from" '.data[$from.valuesKey // "values.yaml"]' <<< "$configmap" > "$values"; then
      jq -r '"valuesFrom: no key \(.valuesKey // "values.yaml") in the ConfigMap \(.name)"' <<< "$from" >&2
      return 1
    fi
    args+=(--values "$values")
  done < <(jq -c '.spec.valuesFrom // [] | .[] | select(.kind == "ConfigMap")' <<< "$release")
  while read -r path; do
    args+=(--set-string "$path=placeholder")
  done < <(jq -r '.spec.valuesFrom // [] | .[] | select(.kind == "Secret") | .targetPath' <<< "$release")

  helm template "$name" "$chart" --namespace "$namespace" --kube-version "$kubernetes" --include-crds --skip-tests \
    "${args[@]}" --values <(jq '.spec.values // {}' <<< "$release")
}

echo "Rendering the Helm charts for Kubernetes $kubernetes"
jobs=()
while read -r release; do
  name=$(jq -r '.metadata.namespace + "-" + .metadata.name' <<< "$release")
  render "$release" > "$WORK/charts/$name.yaml" 2> "$WORK/charts/$name.log" &
  jobs+=("$!:$name")
done < <(jq -c '.[] | select(.kind == "HelmRelease")' "$WORK/objects.json")
helm template traefik-crd "$traefik_crds" --include-crds > "$WORK/charts/traefik-crd.yaml" 2> "$WORK/charts/traefik-crd.log" &
jobs+=("$!:traefik-crd")
for job in "${jobs[@]}"; do
  if ! wait "${job%%:*}"; then
    error "${job#*:}: the chart does not render: $(tail -n 3 "$WORK/charts/${job#*:}.log" | tr '\n' ' ')"
  fi
done
# For k3s-diff.sh: the script got this far, whatever the errors above.
touch "$WORK/rendered"

# --- Schemas ---

# A JSON schema for each version of each CRD. `strict` refuses the fields that the CRD does not have,
# except those that Kubernetes adds to all of them.
yq ea -o json -I 0 '[select(.kind == "CustomResourceDefinition")]' "$WORK"/builds/*.yaml "$WORK"/charts/*.yaml \
  | jq -c '
    def strict: walk(
      if type == "object" and .type? == "object" and (.properties? | type) == "object"
        and (has("additionalProperties") or .["x-kubernetes-preserve-unknown-fields"]? == true | not)
      then .additionalProperties = false else . end);
    .[] | .spec as $crd | $crd.versions[] | select(.schema.openAPIV3Schema)
    | {file: "\($crd.group)_\($crd.names.kind | ascii_downcase)_\(.name).json", schema: (
        {properties: {apiVersion: {type: "string"}, kind: {type: "string"}, metadata: {type: "object"}}}
        * .schema.openAPIV3Schema | strict)}' \
  | while read -r crd; do
    jq '.schema' <<< "$crd" > "$WORK/schemas/$(jq -r '.file' <<< "$crd")"
  done

echo "Validating against Kubernetes $minor and $(find "$WORK/schemas" -name '*.json' | wc -l) CRD schemas"
# HelmChartConfig: its CRD is inside the k3s binary.
validate() {
  kubeconform -strict -summary -kubernetes-version "$minor.0" -skip CustomResourceDefinition,HelmChartConfig \
    -schema-location default \
    -schema-location "$WORK/schemas/{{ .Group }}_{{ .ResourceKind }}_{{ .ResourceAPIVersion }}.json" "$@"
}
validate "$WORK"/builds/*.yaml || error "a manifest does not match its schema"
validate "$WORK"/charts/*.yaml || error "a Helm chart renders a manifest that does not match its schema"

exit "$failed"
