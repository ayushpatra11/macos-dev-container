#!/usr/bin/env bash
# Throwaway file for testing the review panel.
set -euo pipefail

fetch() { # url, output file
  local tries=3
  for ((i = 0; i < tries; i++)); do
    curl -sL --fail --connect-timeout 10 --max-time 300 "$1" -o "$2.part" &&
      mv "$2.part" "$2" && return 0
    sleep 1
  done
  rm -f "$2.part"
  return 1
}

fetch "$1" "$2"
