#!/bin/bash
# run-baseline.sh — Establishes baseline scores for a skill
# Usage: ./run-baseline.sh <skill-name>
# Runs scenarios against the current SKILL.md and saves baseline.json

set -euo pipefail

SKILL="$1"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILLS_DIR="$(dirname "$(dirname "$SCRIPT_DIR")")"
SKILL_DIR="$SKILLS_DIR/$SKILL"
AR_DIR="$SKILL_DIR/autoresearch"
LIB_DIR="$SCRIPT_DIR"

echo "Establishing baseline for: $SKILL"

SKILL_CONTENT=$(cat "$SKILL_DIR/SKILL.md")
SCENARIOS_CONTENT=$(cat "$AR_DIR/scenarios.yaml")

# Run scenarios
SCENARIO_NAMES=$(python3 -c "
import yaml
with open('$AR_DIR/scenarios.yaml') as f:
    data = yaml.safe_load(f)
for s in data['scenarios']:
    print(s['name'])
")

SCENARIO_OUTPUTS=""

for scenario_name in $SCENARIO_NAMES; do
  USER_INPUT=$(python3 -c "
import yaml
with open('$AR_DIR/scenarios.yaml') as f:
    data = yaml.safe_load(f)
for s in data['scenarios']:
    if s['name'] == '$scenario_name':
        print(s['user_input'])
        break
")

  echo "  Running scenario: $scenario_name"
  OUTPUT=$(claude -p "$USER_INPUT" \
    --allowedTools "" \
    --max-budget-usd 0.50 \
    --output-format text \
    --append-system-prompt "You are testing a skill. Follow the instructions in this skill definition exactly: $SKILL_CONTENT" \
    2>/dev/null || echo "ERROR: scenario execution failed")

  SCENARIO_OUTPUTS="$SCENARIO_OUTPUTS

=== Scenario: $scenario_name ===
$OUTPUT
"
done

# Judge outputs
JUDGE_PROMPT=$(cat "$LIB_DIR/judge-prompt.md")

FULL_JUDGE_PROMPT=$(cat <<JUDGE_EOF
$JUDGE_PROMPT

## Scenarios definition
\`\`\`yaml
$SCENARIOS_CONTENT
\`\`\`

## Skill outputs to evaluate
$SCENARIO_OUTPUTS

Responde SOLO en JSON válido. Sin markdown, sin explicaciones.
JUDGE_EOF
)

echo "  Judging outputs..."
SCORES_JSON=$(claude -p "$FULL_JUDGE_PROMPT" --max-budget-usd 0.50 --output-format text 2>/dev/null || echo "{}")

# Calculate composite score
SCORE=$(echo "$SCORES_JSON" | python3 -c "
import json, sys, yaml

try:
    scores = json.load(sys.stdin)
except:
    scores = {}

with open('$AR_DIR/program.yaml') as f:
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
    score = total / weight_sum
else:
    score = 0

print(f'{score:.3f}')
" 2>/dev/null || echo "0")

echo "  Baseline score: $SCORE"

# Save baseline
python3 -c "
import json
baseline = {
    'score': float('$SCORE'),
    'experiment': 0,
    'hypothesis': 'baseline (original SKILL.md)',
    'run_scores': [float('$SCORE')],
    'timestamp': '$(date -u +%Y-%m-%dT%H:%M:%SZ)',
    'raw_scores': $SCORES_JSON
}
with open('$AR_DIR/baseline.json', 'w') as f:
    json.dump(baseline, f, indent=2)
" 2>/dev/null || python3 -c "
import json
baseline = {
    'score': float('$SCORE'),
    'experiment': 0,
    'hypothesis': 'baseline (original SKILL.md)',
    'run_scores': [float('$SCORE')],
    'timestamp': '$(date -u +%Y-%m-%dT%H:%M:%SZ)'
}
with open('$AR_DIR/baseline.json', 'w') as f:
    json.dump(baseline, f, indent=2)
"

echo "  Baseline saved to: $AR_DIR/baseline.json"
