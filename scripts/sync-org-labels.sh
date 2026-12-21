#!/usr/bin/env bash
set -euo pipefail

org="z-korp"
dry_run=false

usage() {
  cat <<'EOF'
Usage: sync-org-labels.sh [--org <org>] [--dry-run] [-h|--help]

Sync standard org labels across all non-archived repositories in a GitHub organization.

Options:
  --org <org>   GitHub organization name (default: z-korp)
  --dry-run     Query repositories and print sync commands without mutating labels
  -h, --help    Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      dry_run=true
      shift
      ;;
    --org)
      if [[ $# -lt 2 || -z "${2:-}" ]]; then
        echo "error: --org requires a non-empty value" >&2
        exit 1
      fi
      org="$2"
      shift 2
      ;;
    --org=*)
      org="${1#*=}"
      if [[ -z "$org" ]]; then
        echo "error: --org requires a non-empty value" >&2
        exit 1
      fi
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

LABELS=(
  "triage|fbca04|New work unit awaiting scoping or triage"
  "ready|0e8a16|Scoped work unit ready for execution"
  "bug|d73a4a|Defect with reproduction and root cause"
  "feature|1d76db|New or changed behavior"
  "devex|5319e7|Tooling, CI, templates, or mechanical guardrails"
)

repos=()
while IFS= read -r repo; do
  [[ -n "$repo" ]] && repos+=("$repo")
done < <(gh repo list "$org" --no-archived --limit 1000 --json nameWithOwner --jq '.[].nameWithOwner' | sort)

if [[ ${#repos[@]} -eq 0 ]]; then
  echo "error: no non-archived repositories found for org '$org'" >&2
  exit 1
fi

for repo in "${repos[@]}"; do
  for entry in "${LABELS[@]}"; do
    IFS='|' read -r name color desc <<< "$entry"
    if [[ "$dry_run" == true ]]; then
      printf '[dry-run] gh label create "%s" --repo "%s" --color "%s" --description "%s" --force\n' \
        "$name" "$repo" "$color" "$desc"
    else
      gh label create "$name" --repo "$repo" --color "$color" --description "$desc" --force
    fi
  done
done
