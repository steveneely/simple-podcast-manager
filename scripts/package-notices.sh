#!/bin/zsh
set -euo pipefail

repo_root=${0:A:h:h}
action=${1:?Expected copy or verify}
resources=${2:?Expected app Resources directory}

process_notice() {
  local source_file=$1 destination=$2
  if [[ ! -s "$source_file" ]]; then
    echo "Missing upstream notice: $source_file" >&2
    exit 1
  fi
  case "$action" in
    copy) install -m 644 "$source_file" "$resources/$destination" ;;
    verify) cmp "$source_file" "$resources/$destination" ;;
    *) exit 2 ;;
  esac
}

process_notice "$repo_root/THIRD_PARTY_NOTICES.md" THIRD_PARTY_NOTICES.md
for package in FeedKit GRDB.swift Sparkle; do
  process_notice "$repo_root/.build/checkouts/$package/LICENSE" "$package-LICENSE.txt"
done
