#!/bin/bash
# score.sh — Calculate composite score from judge JSON output
# Usage: ./score.sh <scores.json> <program.yaml>
# Outputs: single float score

set -euo pipefail

SCORES_FILE="$1"
PROGRAM_FILE="${2:-}"

if [[ -z "$PROGRAM_FILE" ]]; then
  # Try to find program.yaml relative to scores file
  PROGRAM_FILE="$(dirname "$SCORES_FILE")/../program.yaml"
fi

python3 -c "
import json, yaml, sys

with open('$SCORES_FILE') as f:
    try:
        scores = json.load(f)
    except:
        print('0')
        sys.exit(0)

with open('$PROGRAM_FILE') as f:
    program = yaml.safe_load(f)

total = 0
weight_sum = 0
for metric in program.get('metrics', []):
    name = metric['name']
    weight = metric.get('weight', 0.25)
    value = scores.get(name, 0)
    if isinstance(value, (int, float)):
        total += value * weight
        weight_sum += weight

if weight_sum > 0:
    print(f'{total / weight_sum:.3f}')
else:
    print('0')
"
