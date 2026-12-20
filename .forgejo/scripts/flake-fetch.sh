#!/usr/bin/env bash
# Copies to the Nix store every input of the flake, in at most ATTEMPTS tries (5 by default). The
# evaluation alone leaves some of them in the cache of the user, which a job loses, and fails at the
# first download that stalls.
#
# Usage: flake-fetch.sh [FLAKE]
set -euo pipefail

flake=${1:-./nix}
attempts=${ATTEMPTS:-5}

for ((attempt = 1; ; attempt++)); do
  if nix flake archive --no-update-lock-file "$flake"; then exit; fi
  echo "::warning::Attempt $attempt of $attempts to fetch the inputs failed."
  if [ "$attempt" -ge "$attempts" ]; then exit 1; fi
  sleep $((attempt * 5))
done
