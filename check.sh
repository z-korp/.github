#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$repo_root"

work_unit=".github/ISSUE_TEMPLATE/work-unit.yml"
issue_config=".github/ISSUE_TEMPLATE/config.yml"
pr_template=".github/pull_request_template.md"
sync_script="scripts/sync-org-labels.sh"

if python3 -c "import yaml" >/dev/null 2>&1; then
  python3 - "$work_unit" "$issue_config" <<'PY'
import sys
import yaml

work_unit_path, config_path = sys.argv[1], sys.argv[2]

with open(work_unit_path, "r", encoding="utf-8") as fh:
    work_unit = yaml.safe_load(fh)

assert isinstance(work_unit, dict), "work-unit.yml must be a YAML mapping"
assert work_unit.get("name"), "work-unit.yml missing name"
assert work_unit.get("description"), "work-unit.yml missing description"
labels = work_unit.get("labels")
assert isinstance(labels, list) and "triage" in labels, "work-unit.yml must include 'triage' label"

body = work_unit.get("body")
assert isinstance(body, list) and len(body) == 3, f"work-unit.yml must have exactly 3 body fields, got {len(body) if isinstance(body, list) else type(body)}"
expected_labels = ["Why", "Scope & Out-of-scope", "Proof (Done means)"]
actual_labels = []
for field in body:
    assert field.get("type") == "textarea", f"field {field.get('id')} must be textarea"
    attrs = field.get("attributes") or {}
    actual_labels.append(attrs.get("label"))
    validations = field.get("validations") or {}
    assert validations.get("required") is True, f"field {attrs.get('label')} must be required"
assert actual_labels == expected_labels, f"expected fields {expected_labels}, got {actual_labels}"

with open(config_path, "r", encoding="utf-8") as fh:
    cfg = yaml.safe_load(fh)

assert isinstance(cfg, dict), "config.yml must be a YAML mapping"
assert cfg.get("blank_issues_enabled") is False, "config.yml must set blank_issues_enabled: false"
PY
elif ruby -ryaml -e "exit 0" >/dev/null 2>&1; then
  ruby -ryaml -e '
    wu = YAML.safe_load(File.read(ARGV[0]))
    raise "work-unit.yml must be a mapping" unless wu.is_a?(Hash)
    raise "work-unit.yml missing name" if wu["name"].to_s.empty?
    raise "work-unit.yml missing description" if wu["description"].to_s.empty?
    raise "work-unit.yml missing triage label" unless Array(wu["labels"]).include?("triage")
    body = wu["body"]
    raise "work-unit.yml must have 3 body fields" unless body.is_a?(Array) && body.length == 3
    expected = ["Why", "Scope & Out-of-scope", "Proof (Done means)"]
    actual = body.map do |f|
      raise "field must be textarea" unless f["type"] == "textarea"
      raise "field must be required" unless f.dig("validations", "required") == true
      f.dig("attributes", "label")
    end
    raise "unexpected field labels: #{actual}" unless actual == expected
    cfg = YAML.safe_load(File.read(ARGV[1]))
    raise "config.yml must set blank_issues_enabled: false" unless cfg.is_a?(Hash) && cfg["blank_issues_enabled"] == false
  ' "$work_unit" "$issue_config"
else
  echo "FAIL: neither python3+PyYAML nor ruby+yaml is available" >&2
  exit 1
fi
echo "PASS: YAML syntax and schema ($work_unit, $issue_config)"

if [[ ! -f "$pr_template" ]]; then
  echo "FAIL: missing $pr_template" >&2
  exit 1
fi
pr_lines="$(wc -l < "$pr_template" | tr -d ' ')"
if [[ "$pr_lines" -ge 40 ]]; then
  echo "FAIL: $pr_template has $pr_lines lines (must be < 40)" >&2
  exit 1
fi
required_headings=(
  "## Why"
  "## What changed"
  "## Scope"
  "## Blast Radius"
  "## Verification"
)
for heading in "${required_headings[@]}"; do
  if ! grep -Fxq "$heading" "$pr_template"; then
    echo "FAIL: $pr_template missing heading '$heading'" >&2
    exit 1
  fi
done
echo "PASS: PR template ($pr_template: ${pr_lines} lines, 5 required headings)"

if [[ -d ".github/workflows" ]] && [[ -n "$(find .github/workflows -type f 2>/dev/null)" ]]; then
  echo "FAIL: .github/workflows contains files (zero workflows allowed)" >&2
  exit 1
fi
echo "PASS: zero .github/workflows files"

bash -n "$sync_script"
bash -n "./check.sh"
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck "$sync_script" "./check.sh"
  echo "PASS: bash -n and shellcheck ($sync_script, ./check.sh)"
else
  echo "PASS: bash -n ($sync_script, ./check.sh); shellcheck not installed"
fi

dry_run_output="$("./$sync_script" --dry-run)"
if [[ -z "$dry_run_output" ]]; then
  echo "FAIL: $sync_script --dry-run produced empty output" >&2
  exit 1
fi
line_count="$(printf '%s\n' "$dry_run_output" | wc -l | tr -d ' ')"
repo_count="$(printf '%s\n' "$dry_run_output" | awk -F'--repo "' '{print $2}' | awk -F'"' '{print $1}' | sort -u | wc -l | tr -d ' ')"
echo "PASS: $sync_script --dry-run ($repo_count non-archived repos, $line_count planned label operations)"
echo "Sample dry-run lines:"
printf '%s\n' "$dry_run_output" | head -n 5
