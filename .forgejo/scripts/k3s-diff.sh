#!/usr/bin/env nix
#! nix shell --inputs-from ../../nix nixpkgs#dyff --command bash
# shellcheck shell=bash
# Prints, in Markdown, what the current branch changes in the cluster: the difference between what
# Flux and the Helm charts would apply, before and after it.
#
# Usage: k3s-diff.sh [BASE]
#   BASE: the branch to compare with, from where the current one left it (origin/main by default)
#   MAX_LINES: how many lines of difference to show in all (1000 by default)
set -euo pipefail

scripts=$(dirname "$(realpath "${BASH_SOURCE[0]}")")
check=$scripts/k3s-check.sh
left=${MAX_LINES:-1000}
base=$(git merge-base "${1:-origin/main}" HEAD)

work=$(mktemp -d)
trap 'git worktree remove --force "$work/tree" 2> /dev/null; rm -rf "$work"' EXIT
git worktree add --quiet --detach "$work/tree" "$base"

# The workflow only fetches the inputs of the branch.
if ! git diff --quiet "$base" HEAD -- nix/flake.lock; then
  "$scripts/flake-fetch.sh" "$work/tree/nix" >&2
fi

echo "Rendering $base, then the branch" >&2
# What the base does not build would show as new. That it fails its schemas does not matter here.
complete=true
if ! (cd "$work/tree" && WORK=$work/before "$check") > "$work/before.log" 2>&1 \
  && grep -E '::error::.* does not (build|render)' "$work/before.log" >&2; then
  complete=false
fi
# Stopped halfway, by a download for example: all the charts would show as new.
if [ ! -e "$work/before/rendered" ]; then
  cat "$work/before.log" >&2
  echo "::error::The rendering of $base did not finish: no difference to show." >&2
  exit 1
fi
if ! WORK=$work/after "$check" >&2; then
  echo "The manifests do not pass the check: no difference to show, see the workflow \`k3s\`."
  exit
fi

changes=0
for file in $(cd "$work" && find before/{builds,charts} after/{builds,charts} -name '*.yaml' | cut -d / -f 2- | sort -u); do
  touch "$work/before/$file" "$work/after/$file"
  # Without the labels that repeat the version of a chart on every object, nor the texts of the CRDs.
  diff=$(dyff between --omit-header --output gitea \
    --exclude-regexp '/metadata/labels/(helm\.sh/chart|app\.kubernetes\.io/version)$|/openAPIV3Schema/.*/description$' \
    "$work/before/$file" "$work/after/$file")
  if [ -z "$diff" ]; then continue; fi
  changes=$((changes + 1))

  name=$(basename "$file" .yaml)
  if [ "$(dirname "$file")" = charts ]; then name="$name (Helm)"; fi
  lines=$(wc -l <<< "$diff")
  printf '<details><summary><b>%s</b>, %s lines</summary>\n\n````diff\n' "$name" "$lines"
  head -n "$left" <<< "$diff"
  if [ "$lines" -gt "$left" ]; then echo "# $((lines - left)) more lines, see .forgejo/scripts/k3s-diff.sh"; fi
  left=$((lines > left ? 0 : left - lines))
  printf '````\n\n</details>\n'
done

if [ "$changes" = 0 ]; then echo "Nothing changes in the cluster."; fi
if [ "$complete" = false ]; then
  printf '\n%s does not build itself: some of this may not be new.\n' "${base:0:7}"
fi
