#!/usr/bin/env bash
# Prepare a Flux upgrade in the working tree: regenerate gotk-components.yaml
# with the same components and install flags, migrate the Flux manifests of
# the repository, then check them against the new CRDs and render them.
#
# It never commits: the caller (.forgejo/workflows/flux-upgrade.yaml) does.
#
# Usage: flux-upgrade.sh plan [vX.Y.Z]
#          Pick the target version: the argument, else FLUX_TARGET_VERSION,
#          else the next step: the latest patch of the current minor, or, when
#          already on it, the latest patch of the next minor. One minor at a
#          time, as `flux migrate` expects. Writes `current` and `target` to
#          GITHUB_OUTPUT; `target` is empty when Flux is up to date.
#        flux-upgrade.sh apply
#          Upgrade the working tree to the planned version, then check it.
#          FLUX_CURRENT_BIN and FLUX_TARGET_BIN: the flux CLI of the current
#          and of the target version, installed by fluxcd/flux2/action.
#
# Needs: bash, curl, git, sha256sum.
# Env:   YQ_VERSION   download and verify this mikefarah/yq release (pinned in
#                     the workflow); unset: use the yq on PATH
#        GITHUB_TOKEN (optional, raises the GitHub API rate limit)
#        OUTPUT_DIR   state shared by plan and apply (default /tmp/flux-upgrade):
#          from-version, version, releases   written by plan
#          title, body.md                    pull request, written by apply
#          status                            "ok", or "blocked" when a check failed
set -euo pipefail

REPO_ROOT=$(git rev-parse --show-toplevel)
FLUX_DIR=k3s/cluster/home/flux/flux-system
COMPONENTS_FILE=$FLUX_DIR/gotk-components.yaml
OUTPUT_DIR=${OUTPUT_DIR:-/tmp/flux-upgrade}
COMMAND=${1:-}
[[ $COMMAND == plan || $COMMAND == apply ]] || { echo "usage: $0 plan [vX.Y.Z] | apply" >&2; exit 2; }
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUTPUT_DIR" "$WORK/bin"
cd "$REPO_ROOT"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*" >&2; }
die() { printf '::error::%s\n' "$*" >&2; exit 1; }

case "$(uname -m)" in
  x86_64) ARCH=amd64 ;;
  aarch64 | arm64) ARCH=arm64 ;;
  *) die "unsupported architecture $(uname -m)" ;;
esac

gh_curl() {
  local auth=()
  [[ -n ${GITHUB_TOKEN:-} ]] && auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
  curl -fsSL --retry 3 "${auth[@]}" "$@"
}

# --- Tools ------------------------------------------------------------------

install_yq() {
  local base=https://github.com/mikefarah/yq/releases/download/$YQ_VERSION
  local asset=yq_linux_$ARCH
  gh_curl -o "$WORK/$asset" "$base/$asset"
  gh_curl -o "$WORK/yq-checksums" "$base/checksums"
  gh_curl -o "$WORK/yq-order" "$base/checksums_hashes_order"
  # checksums: "<file> <hash 1> <hash 2>...", in the order of checksums_hashes_order.
  local column expected
  column=$(grep -n '^SHA-256$' "$WORK/yq-order" | cut -d: -f1)
  expected=$(awk -v f="$asset" -v c="$((column + 1))" '$1 == f { print $c }' "$WORK/yq-checksums")
  [[ -n $expected ]] || die "no SHA-256 for $asset in yq $YQ_VERSION checksums"
  echo "$expected  $WORK/$asset" | sha256sum -c --quiet - || die "yq checksum mismatch"
  install -m 0755 "$WORK/$asset" "$WORK/bin/yq"
}

PATH=$WORK/bin:$PATH
if [[ -n ${YQ_VERSION:-} ]]; then
  log "Installing yq $YQ_VERSION"
  install_yq
else
  command -v yq >/dev/null || die "set YQ_VERSION, or put mikefarah/yq v4 on PATH"
  yq --version 2>&1 | grep -q 'mikefarah' || die "the yq on PATH is not mikefarah/yq"
fi

# --- Current installation ---------------------------------------------------

[[ -f $COMPONENTS_FILE ]] || die "$COMPONENTS_FILE not found"
CURRENT=$(sed -n 's/^# Flux Version: \(v[0-9.]*\)$/\1/p' "$COMPONENTS_FILE")
COMPONENTS=$(sed -n 's/^# Components: \(.*\)$/\1/p' "$COMPONENTS_FILE")
[[ -n $CURRENT && -n $COMPONENTS ]] || die "no Flux Version/Components header in $COMPONENTS_FILE"
log "Current: Flux $CURRENT, components $COMPONENTS"
semver_gt() { [[ $1 != "$2" && $(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n1) == "$1" ]]; }

# --- plan -------------------------------------------------------------------

plan() {
  local releases target
  releases=$(gh_curl "https://api.github.com/repos/fluxcd/flux2/releases?per_page=100" \
    | yq -p json -o tsv '.[] | select(.draft == false and .prerelease == false) | .tag_name' \
    | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V)

  target=${1:-${FLUX_TARGET_VERSION:-}}
  if [[ -n $target ]]; then
    [[ $target == v* ]] || target=v$target
    grep -qxF "$target" <<<"$releases" || die "Flux $target is not a published release"
    semver_gt "$target" "$CURRENT" || die "Flux $target is not newer than $CURRENT"
  else
    minor_of() { cut -d. -f1-2 <<<"$1"; }
    local same_minor next_minor
    same_minor=$(grep -F "$(minor_of "$CURRENT")." <<<"$releases" | tail -n1)
    if semver_gt "$same_minor" "$CURRENT"; then
      target=$same_minor
    else
      next_minor=$(while read -r tag; do if semver_gt "$tag" "$CURRENT"; then minor_of "$tag"; fi; done <<<"$releases" \
        | sort -uV | head -n1)
      [[ -n $next_minor ]] && target=$(grep -F "$next_minor." <<<"$releases" | tail -n1)
    fi
  fi

  echo "$CURRENT" >"$OUTPUT_DIR/from-version"
  echo "$target" >"$OUTPUT_DIR/version"
  echo "$releases" >"$OUTPUT_DIR/releases"
  if [[ -n ${GITHUB_OUTPUT:-} ]]; then
    echo "current=${CURRENT#v}" >>"$GITHUB_OUTPUT"
    echo "target=${target#v}" >>"$GITHUB_OUTPUT"
  fi
  if [[ -z $target ]]; then
    log "Flux $CURRENT is the latest release: nothing to do"
  else
    log "Target: Flux $target"
  fi
}

if [[ $COMMAND == plan ]]; then
  plan "${2:-}"
  exit 0
fi

# --- apply ------------------------------------------------------------------

TARGET=$(cat "$OUTPUT_DIR/version" 2>/dev/null) || die "run '$0 plan' first"
[[ -n $TARGET ]] || die "Flux $CURRENT is up to date: nothing to apply"
[[ $(cat "$OUTPUT_DIR/from-version") == "$CURRENT" ]] || die "$COMPONENTS_FILE changed since '$0 plan'"
RELEASES=$(cat "$OUTPUT_DIR/releases")

# check_flux <binary> <expected version>
check_flux() {
  [[ -x ${1:-} ]] || die "flux CLI for $2 not found: set FLUX_CURRENT_BIN and FLUX_TARGET_BIN"
  local version
  version=$("$1" version --client | sed -n 's/^flux: //p')
  [[ $version == "$2" ]] || die "$1 is flux $version, expected $2"
}
check_flux "${FLUX_CURRENT_BIN:-}" "$CURRENT"
check_flux "${FLUX_TARGET_BIN:-}" "$TARGET"
flux() { "$FLUX_TARGET_BIN" "$@"; }

# Install flags that `flux install` bakes into the manifests. The export of
# the current version is compared with the committed file below, so a flag
# missed here fails the job instead of being dropped silently.
first_arg() { grep -m1 -oE -- "- --$1=[^ ]+" "$COMPONENTS_FILE" | cut -d= -f2-; }
FLAGS=(--components="$COMPONENTS")
REGISTRY=$(grep -m1 -oE 'image: [^ ]+/source-controller:' "$COMPONENTS_FILE" \
  | sed -E 's#^image: (.*)/source-controller:$#\1#')
[[ -n $REGISTRY ]] && FLAGS+=(--registry="$REGISTRY")
WATCH_ALL=$(first_arg watch-all-namespaces)
[[ -n $WATCH_ALL ]] && FLAGS+=(--watch-all-namespaces="$WATCH_ALL")
LOG_LEVEL=$(first_arg log-level)
[[ -n $LOG_LEVEL ]] && FLAGS+=(--log-level="$LOG_LEVEL")
CLUSTER_DOMAIN=$(first_arg storage-adv-addr | sed -nE 's#^source-controller\.\$\(RUNTIME_NAMESPACE\)\.svc\.(.+)\.$#\1#p')
[[ -n $CLUSTER_DOMAIN ]] && FLAGS+=(--cluster-domain="$CLUSTER_DOMAIN")
if grep -q '^kind: NetworkPolicy$' "$COMPONENTS_FILE"; then
  FLAGS+=(--network-policy=true)
else
  FLAGS+=(--network-policy=false)
fi
if grep -qE '^\s+(tolerations|imagePullSecrets):' "$COMPONENTS_FILE"; then
  die "tolerations or imagePullSecrets found in $COMPONENTS_FILE: add --toleration-keys / --image-pull-secret support to this script"
fi
log "Install flags: ${FLAGS[*]}"

# --- Reproduce the current installation -------------------------------------

log "Checking that flux $CURRENT reproduces $COMPONENTS_FILE"
"$FLUX_CURRENT_BIN" install "${FLAGS[@]}" --export >"$WORK/current.yaml"
if ! diff -u "$COMPONENTS_FILE" "$WORK/current.yaml" >"$WORK/current.diff"; then
  cat "$WORK/current.diff" >&2
  die "$COMPONENTS_FILE differs from 'flux install --export' of $CURRENT with the detected flags (manual edit or unsupported flag): fix it before upgrading"
fi

# --- Upgrade ----------------------------------------------------------------

log "Generating $COMPONENTS_FILE with flux $TARGET"
flux install "${FLAGS[@]}" --export >"$COMPONENTS_FILE"

log "Migrating the Flux manifests of the repository to the APIs of $TARGET"
flux migrate -f . --yes >&2

# --- Checks -----------------------------------------------------------------

PROBLEMS=()

# API versions used by the repository, against the CRDs of the target.
# Catches what `flux migrate` does not rewrite (healthChecks, dependsOn with
# apiVersion...) and kinds whose controller is not in the components.
# shellcheck disable=SC2016 # yq variables, not shell ones
yq e 'select(.kind == "CustomResourceDefinition") | .spec as $s | .spec.versions[]
  | $s.group + "/" + .name + " " + $s.names.kind + " " + ((.served // false) | tostring) + " " + ((.deprecated // false) | tostring)' \
  "$COMPONENTS_FILE" | grep -v '^---$' >"$WORK/crds"

mapfile -t MANIFESTS < <(git ls-files '*.yaml' '*.yml' | grep -vxF "$COMPONENTS_FILE")
yq e '.. | select(tag == "!!map" and has("apiVersion") and has("kind"))
  | select(.apiVersion | test("toolkit\.fluxcd\.io/"))
  | .apiVersion + " " + .kind + " " + filename' "${MANIFESTS[@]}" 2>/dev/null \
  | grep -v '^---$' | sort -u >"$WORK/used"

while read -r api kind file; do
  line=$(awk -v a="$api" -v k="$kind" '$1 == a && $2 == k' "$WORK/crds")
  if [[ -z $line ]]; then
    if awk -v k="$kind" -v g="${api%/*}" '$2 == k && index($1, g "/") == 1 { found = 1 } END { exit !found }' "$WORK/crds"; then
      PROBLEMS+=("\`$file\`: \`$api\` \`$kind\` is no longer served by Flux $TARGET")
    else
      PROBLEMS+=("\`$file\`: \`$kind\` (\`$api\`) has no CRD in the components \`$COMPONENTS\`")
    fi
  elif [[ $(cut -d' ' -f3 <<<"$line") != true ]]; then
    PROBLEMS+=("\`$file\`: \`$api\` \`$kind\` is not served by Flux $TARGET")
  elif [[ $(cut -d' ' -f4 <<<"$line") == true ]]; then
    PROBLEMS+=("\`$file\`: \`$api\` \`$kind\` is deprecated in Flux $TARGET")
  fi
done <"$WORK/used"

# Render every Flux Kustomization of the repository, offline.
log "Rendering the Flux Kustomizations"
# In a copy where files encrypted whole by SOPS (apiVersion and kind
# included) become placeholder Secrets: they cannot be decrypted here.
RENDER=$WORK/render
mkdir -p "$RENDER"
git ls-files -z | xargs -0 cp --parents -t "$RENDER" # working tree, migrated files included
STUBS=0
while read -r file; do
  printf 'apiVersion: v1\nkind: Secret\nmetadata:\n  name: sops-placeholder-%s\n' "$STUBS" >"$RENDER/$file"
  STUBS=$((STUBS + 1))
done < <(grep -lE '^apiVersion: ENC\[' "${MANIFESTS[@]}" || true)
log "$STUBS fully encrypted SOPS files replaced by placeholders"

RENDERED=0
while read -r file index; do
  yq e "select(document_index == $index)" "$file" >"$WORK/ks.yaml"
  name=$(yq e '.metadata.name' "$WORK/ks.yaml")
  path=$(yq e '.spec.path' "$WORK/ks.yaml")
  if ! (cd "$RENDER" && flux build kustomization "$name" --path "./${path#./}" \
    --kustomization-file "$WORK/ks.yaml" --dry-run >/dev/null 2>"$WORK/build.err"); then
    PROBLEMS+=("\`$file\`: Kustomization \`$name\` does not render: $(tr '\n' ' ' <"$WORK/build.err" | cut -c1-300)")
  fi
  RENDERED=$((RENDERED + 1))
done < <(yq e 'select(.apiVersion == "kustomize.toolkit.fluxcd.io/*" and .kind == "Kustomization")
  | filename + " " + (document_index | tostring)' "${MANIFESTS[@]}" | grep -v '^---$')
log "$RENDERED Kustomizations rendered"

# --- Pull request text ------------------------------------------------------

images() { grep -oE 'image: [^ ]+' "$1" | sed 's/^image: //' | sort; }
git show "HEAD:$COMPONENTS_FILE" >"$WORK/before.yaml"

MINOR_CHANGE=false
[[ $(cut -d. -f1-2 <<<"$CURRENT") != $(cut -d. -f1-2 <<<"$TARGET") ]] && MINOR_CHANGE=true

{
  echo "Upgrade Flux from \`$CURRENT\` to \`$TARGET\`."
  echo
  echo "Components (unchanged): \`$COMPONENTS\`"
  echo
  echo "| Controller | Before | After |"
  echo "| --- | --- | --- |"
  join -a1 -a2 -e '-' -o 0,1.2,2.2 \
    <(images "$WORK/before.yaml" | sed -E 's#^.*/([^/:]+):(.*)$#\1 \2#' | sort) \
    <(images "$COMPONENTS_FILE" | sed -E 's#^.*/([^/:]+):(.*)$#\1 \2#' | sort) \
    | awk '{ printf "| %s | `%s` | `%s` |\n", $1, $2, $3 }'
  echo
  echo "Install flags kept: \`${FLAGS[*]}\`"
  echo
  echo "## Release notes"
  echo
  while read -r tag; do
    if semver_gt "$tag" "$CURRENT" && ! semver_gt "$tag" "$TARGET"; then
      echo "- [$tag](https://github.com/fluxcd/flux2/releases/tag/$tag)"
    fi
  done <<<"$RELEASES"
  echo
  echo "## Checks"
  echo
  echo "- \`flux install --export\` of $CURRENT reproduces the committed manifests."
  echo "- \`flux migrate -f .\` run with $TARGET."
  echo "- $RENDERED Flux Kustomizations render offline (\`flux build --dry-run\`)."
  if ((${#PROBLEMS[@]})); then
    echo
    echo "> [!WARNING]"
    echo "> **Problems to fix in this branch before merging:**"
    echo ">"
    for p in "${PROBLEMS[@]}"; do echo "> - $p"; done
  else
    echo "- Every Flux API version used in the repository is served, and none is deprecated."
  fi
  echo
  echo "## Before merging"
  echo
  echo "- [ ] Read the release notes above (removed APIs, behaviour changes, required Kubernetes version)."
  echo "- [ ] \`flux check --pre\` against the cluster."
  if $MINOR_CHANGE; then
    echo "- [ ] \`flux migrate\` (cluster mode, with the $CURRENT CLI) so no object is stored in an API version that $TARGET drops."
  fi
  echo
  echo "## After merging"
  echo
  echo "- [ ] \`flux reconcile kustomization flux-system --with-source\`"
  echo "- [ ] \`flux check\`: every controller runs $TARGET."
  echo "- [ ] \`flux get all -A --status-selector ready=false\` is empty."
  echo
  echo "Rollback: revert this pull request. CRDs keep the new stored versions: only roll back within the same minor, or after \`flux migrate\`."
} >"$OUTPUT_DIR/body.md"

TITLE="chore(deps): update fluxcd/flux2 to $TARGET"
if ((${#PROBLEMS[@]})); then
  TITLE="WIP: $TITLE"
  echo blocked >"$OUTPUT_DIR/status"
  printf '::warning::%s\n' "${PROBLEMS[@]}" >&2
else
  echo ok >"$OUTPUT_DIR/status"
fi
echo "$TITLE" >"$OUTPUT_DIR/title"
log "Done: $TITLE (outputs in $OUTPUT_DIR)"
