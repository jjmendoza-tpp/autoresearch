#!/bin/bash
# validate-skill.sh — Validates that a SKILL.md file has valid structure
# Usage: ./validate-skill.sh <path-to-skill.md>
# Exit 0 = valid, Exit 1 = invalid

set -euo pipefail

FILE="$1"

if [[ ! -f "$FILE" ]]; then
  echo "ERROR: File not found: $FILE"
  exit 1
fi

# Check file is not empty
if [[ ! -s "$FILE" ]]; then
  echo "ERROR: File is empty"
  exit 1
fi

# Check YAML frontmatter exists (starts with ---)
FIRST_LINE=$(head -1 "$FILE")
if [[ "$FIRST_LINE" != "---" ]]; then
  echo "ERROR: Missing YAML frontmatter (file must start with ---)"
  exit 1
fi

# Check closing --- exists
CLOSING_LINE=$(tail -n +2 "$FILE" | grep -n "^---$" | head -1 | cut -d: -f1)
if [[ -z "$CLOSING_LINE" ]]; then
  echo "ERROR: Missing closing --- for YAML frontmatter"
  exit 1
fi

# Extract and validate YAML frontmatter
FRONTMATTER=$(head -n $((CLOSING_LINE + 1)) "$FILE" | tail -n +2 | head -n $((CLOSING_LINE - 1)))

# Check required fields using python3 (available on macOS)
echo "$FRONTMATTER" | python3 -c "
import yaml, sys
try:
    data = yaml.safe_load(sys.stdin.read())
    if not isinstance(data, dict):
        print('ERROR: Frontmatter is not a valid YAML mapping')
        sys.exit(1)
    if 'name' not in data:
        print('ERROR: Missing required field: name')
        sys.exit(1)
    if 'description' not in data:
        print('ERROR: Missing required field: description')
        sys.exit(1)
    print('OK: Valid SKILL.md structure')
except yaml.YAMLError as e:
    print(f'ERROR: Invalid YAML: {e}')
    sys.exit(1)
"
