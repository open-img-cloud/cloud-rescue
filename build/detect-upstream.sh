#!/usr/bin/env bash
# Prints the latest upstream Rocky Linux 9 GenericCloud image version (cloud-rescue is built on it) on stdout.
#
# Parses the directory listing at
#   https://dl.rockylinux.org/pub/rocky/9/images/x86_64/
# for versioned image names and prints the highest version
# (e.g. 9.8-20260525.0). Runs in the upstream-watch reusable workflow
# (no KVM needed): keep it portable bash + curl + grep + sort + jq only.

set -euo pipefail

URL='https://dl.rockylinux.org/pub/rocky/9/images/x86_64/'

listing=$(curl -fsL "$URL")
if [[ -z "$listing" ]]; then
  echo "::error::could not fetch $URL" >&2
  exit 1
fi

latest=$(printf '%s\n' "$listing" \
  | grep -oE 'Rocky-9-GenericCloud-Base-(9\.[0-9]+-[0-9]{8}\.[0-9]+)\.x86_64\.qcow2' \
  | sed -E 's#Rocky-9-GenericCloud-Base-(9\.[0-9]+-[0-9]{8}\.[0-9]+)\.x86_64\.qcow2#\1#' \
  | sort -uV \
  | tail -n1)

if [[ -z "$latest" ]]; then
  echo "::error::no versioned Rocky Linux 9 GenericCloud image found in $URL" >&2
  exit 1
fi

# Monthly rebuild: the packages of the image only change with a new build.
# A -rN rebuild of the current version is still current; once its published build is over
# 30 days old, print the next -rN: merging that pull request publishes the same version
# with fresh packages.
MAX_AGE_DAYS=30
current=$(tr -d '[:space:]' < VERSION 2>/dev/null || true)
if [[ "${current%-r*}" == "$latest" ]]; then
  latest=$current
  built=$(curl -fsSL --retry 3 -A openimages-ci \
      https://images.openimages.cloud/cloud-rescue/versions.json \
    | jq -r --arg v "$current" '.versions[] | select(.version == $v) | .built_at') || built=""
  if ! built_s=$(date -d "${built:-none}" +%s 2>/dev/null); then
    echo "::warning::no published build date for $current, no rebuild check" >&2
  elif (( $(date +%s) - built_s > MAX_AGE_DAYS * 86400 )); then
    n=0
    if [[ "$current" =~ -r([0-9]+)$ ]]; then n=${BASH_REMATCH[1]}; fi
    latest="${current%-r*}-r$((n + 1))"
    echo "$current was built on $built: rebuild due as $latest" >&2
  fi
fi

printf '%s\n' "$latest"
