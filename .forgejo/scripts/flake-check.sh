#!/usr/bin/env nix
#! nix shell --inputs-from ../../nix nixpkgs#jq --command bash
# shellcheck shell=bash
# Evaluates every output of the flake, then builds the checks of SYSTEM (x86_64-linux by default).
# Those that need a virtual machine are skipped, with a warning, where Nix cannot start one.
#
# Usage: flake-check.sh [FLAKE]
set -euo pipefail

flake=${1:-./nix}
export SYSTEM=${SYSTEM:-x86_64-linux}

nix flake check --no-build "$flake"

# Asks for a build that needs KVM: with a daemon, /dev/kvm is on its side and not here.
kvm=true
# shellcheck disable=SC2016 # expanded by the builder
nix build --impure --no-link --expr '
  derivation {
    name = "kvm-probe";
    system = builtins.getEnv "SYSTEM";
    builder = "/bin/sh";
    args = [ "-c" "echo > $out" ];
    requiredSystemFeatures = [ "kvm" ];
  }' 2> /dev/null || kvm=false

checks=()
for name in $(nix eval --json "$flake#checks.$SYSTEM" --apply builtins.attrNames | jq -r '.[]'); do
  installable="$flake#checks.$SYSTEM.$name"
  if [ "$kvm" = false ] && nix derivation show "$installable" \
    | jq -e '[.. | .requiredSystemFeatures? // empty | tostring] | any(contains("kvm"))' > /dev/null; then
    echo "::warning::$name needs a virtual machine, which this runner cannot start: skipped."
    continue
  fi
  checks+=("$installable")
done

if [ "${#checks[@]}" -gt 0 ]; then
  nix build --no-link --print-build-logs "${checks[@]}"
fi
