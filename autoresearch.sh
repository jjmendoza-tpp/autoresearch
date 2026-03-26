#!/bin/bash
# autoresearch.sh — Autonomous skill prompt optimizer
# Inspired by Karpathy's autoresearch: iterative mutation → evaluation → keep/revert
#
# Usage:
#   ./autoresearch.sh <skill-name> [--experiments N] [--runs-per N] [--threshold F]
#
# Examples:
#   ./autoresearch.sh web-project-architect --experiments 10
#   ./autoresearch.sh brand-guidelines --experiments 5 --runs-per 2 --threshold 0.03

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILLS_DIR="$(dirname "$SCRIPT_DIR")"
LIB_DIR="$SCRIPT_DIR/lib"

# --- Defaults ---
EXPERIMENTS=20
RUNS_PER=3
THRESHOLD=0.05
SKILL=""

# --- Parse args ---
while [[ $# -gt 0 ]]; do
  case "$1" in
    --experiments) EXPERIMENTS="$2"; shift 2 ;;
    --runs-per)    RUNS_PER="$2"; shift 2 ;;
    --threshold)   THRESHOLD="$2"; shift 2 ;;
    -*)            echo "Unknown flag: $1"; exit 1 ;;
    *)             SKILL="$1"; shift ;;
  esac
done

if [[ -z "$SKILL" ]]; then
  echo "Usage: ./autoresearch.sh <skill-name> [--experiments N] [--runs-per N] [--threshold F]"
  echo ""
  echo "Available skills:"
  for d in "$SKILLS_DIR"/*/; do
    name="$(basename "$d")"
    [[ "$name" == "autoresearch" ]] && continue
    [[ -f "$d/SKILL.md" ]] && echo "  $name"
  done
  exit 1
fi

SKILL_DIR="$SKILLS_DIR/$SKILL"
AR_DIR="$SKILL_DIR/autoresearch"
RESULTS_DIR="$AR_DIR/results"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
LOG_FILE="$AR_DIR/run-$TIMESTAMP.log"

# --- Validate ---
if [[ ! -f "$SKILL_DIR/SKILL.md" ]]; then
  echo "Error: $SKILL_DIR/SKILL.md not found"
  exit 1
fi

if [[ ! -f "$AR_DIR/program.yaml" ]]; then
  echo "Error: $AR_DIR/program.yaml not found. Create it first."
  exit 1
fi

if [[ ! -f "$AR_DIR/scenarios.yaml" ]]; then
  echo "Error: $AR_DIR/scenarios.yaml not found. Create it first."
  exit 1
fi

mkdir -p "$RESULTS_DIR"

# --- Initialize baseline if needed ---
if [[ ! -f "$AR_DIR/baseline.json" ]]; then
  echo "No baseline found. Running baseline evaluation..."
  bash "$LIB_DIR/run-baseline.sh" "$SKILL" | tee -a "$LOG_FILE"
fi

# --- Read hypotheses from program.yaml ---
HYPOTHESIS_COUNT=$(python3 -c "
import yaml, sys
with open('$AR_DIR/program.yaml') as f:
    data = yaml.safe_load(f)
print(len(data.get('hypotheses', [])))
")

if [[ "$HYPOTHESIS_COUNT" -eq 0 ]]; then
  echo "Error: No hypotheses defined in program.yaml"
  exit 1
fi

echo "=== Autoresearch: $SKILL ===" | tee -a "$LOG_FILE"
echo "Experiments: $EXPERIMENTS | Runs per: $RUNS_PER | Threshold: $THRESHOLD" | tee -a "$LOG_FILE"
echo "Hypotheses available: $HYPOTHESIS_COUNT" | tee -a "$LOG_FILE"
echo "Started: $(date)" | tee -a "$LOG_FILE"
echo "---" | tee -a "$LOG_FILE"

IMPROVEMENTS=0
FAILURES=0
ERRORS=0

for i in $(seq 1 "$EXPERIMENTS"); do
  echo "" | tee -a "$LOG_FILE"
  echo ">>> Experiment $i/$EXPERIMENTS" | tee -a "$LOG_FILE"

  # Pick hypothesis (cycle through available ones)
  H_INDEX=$(( (i - 1) % HYPOTHESIS_COUNT ))
  HYPOTHESIS=$(python3 -c "
import yaml
with open('$AR_DIR/program.yaml') as f:
    data = yaml.safe_load(f)
h = data['hypotheses'][$H_INDEX]
print(f\"[{h['id']}] {h['description']}\")
")
  echo "Hypothesis: $HYPOTHESIS" | tee -a "$LOG_FILE"

  # Previous results summary (last 5 experiments)
  PREV_SUMMARY=""
  if ls "$RESULTS_DIR"/*.json 1>/dev/null 2>&1; then
    PREV_SUMMARY=$(ls -t "$RESULTS_DIR"/*.json | head -5 | while read f; do
      basename "$f" | sed 's/.json//'
    done | tr '\n' '; ')
  fi

  # 1. Backup current SKILL.md
  cp "$SKILL_DIR/SKILL.md" "$AR_DIR/.backup.md"

  # 2. Mutate SKILL.md via claude
  MUTATE_PROMPT=$(cat "$LIB_DIR/mutate-prompt.md")
  SKILL_CONTENT=$(cat "$SKILL_DIR/SKILL.md")
  PROGRAM_CONTENT=$(cat "$AR_DIR/program.yaml")

  FULL_MUTATE_PROMPT=$(cat <<MUTATE_EOF
$MUTATE_PROMPT

## Hipótesis a probar
$HYPOTHESIS

## SKILL.md actual
\`\`\`
$SKILL_CONTENT
\`\`\`

## Resultados previos
$PREV_SUMMARY

## program.yaml
\`\`\`yaml
$PROGRAM_CONTENT
\`\`\`

Output SOLO el SKILL.md completo modificado. Sin explicaciones, sin bloques de código envolventes.
MUTATE_EOF
  )

  echo "  Mutating..." | tee -a "$LOG_FILE"
  CANDIDATE=$(claude -p "$FULL_MUTATE_PROMPT" --output-format text --max-budget-usd 0.50 2>>"$LOG_FILE" || true)

  if [[ -z "$CANDIDATE" ]]; then
    echo "  ERROR: Mutation produced empty output, skipping" | tee -a "$LOG_FILE"
    cp "$AR_DIR/.backup.md" "$SKILL_DIR/SKILL.md"
    ((ERRORS++)) || true
    continue
  fi

  # 3. Validate YAML frontmatter
  echo "$CANDIDATE" > "$AR_DIR/.candidate.md"
  if ! bash "$LIB_DIR/validate-skill.sh" "$AR_DIR/.candidate.md" 2>>"$LOG_FILE"; then
    echo "  ERROR: Invalid SKILL.md structure, reverting" | tee -a "$LOG_FILE"
    cp "$AR_DIR/.backup.md" "$SKILL_DIR/SKILL.md"
    ((ERRORS++)) || true
    continue
  fi

  # Check size constraint
  MAX_SIZE=$(python3 -c "
import yaml
with open('$AR_DIR/program.yaml') as f:
    data = yaml.safe_load(f)
print(data.get('constraints', {}).get('max_skill_size_bytes', 30000))
")
  CANDIDATE_SIZE=$(wc -c < "$AR_DIR/.candidate.md")
  if [[ "$CANDIDATE_SIZE" -gt "$MAX_SIZE" ]]; then
    echo "  ERROR: Candidate too large (${CANDIDATE_SIZE}b > ${MAX_SIZE}b), reverting" | tee -a "$LOG_FILE"
    cp "$AR_DIR/.backup.md" "$SKILL_DIR/SKILL.md"
    ((ERRORS++)) || true
    continue
  fi

  # 4. Replace SKILL.md with candidate
  cp "$AR_DIR/.candidate.md" "$SKILL_DIR/SKILL.md"

  # 5. Run scenarios and judge (multiple runs for statistical significance)
  TOTAL_SCORE=0
  RUN_SCORES=""

  for run in $(seq 1 "$RUNS_PER"); do
    echo "  Run $run/$RUNS_PER..." | tee -a "$LOG_FILE"

    # Run all scenarios and collect outputs
    SCENARIO_OUTPUTS=""
    SCENARIO_NAMES=$(python3 -c "
import yaml
with open('$AR_DIR/scenarios.yaml') as f:
    data = yaml.safe_load(f)
for s in data['scenarios']:
    print(s['name'])
")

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
      # Execute skill against scenario
      SCENARIO_OUTPUT=$(claude -p "$USER_INPUT" \
        --allowedTools "" \
        --output-format text \
        --max-budget-usd 0.50 \
        --append-system-prompt "You are testing a skill. Follow the instructions in this skill definition exactly: $(cat "$SKILL_DIR/SKILL.md")" \
        2>>"$LOG_FILE" || echo "ERROR: scenario execution failed")

      echo "$SCENARIO_OUTPUT" > "$AR_DIR/.output-${scenario_name}-run${run}.md"
      SCENARIO_OUTPUTS="$SCENARIO_OUTPUTS

=== Scenario: $scenario_name ===
$SCENARIO_OUTPUT
"
    done

    # 6. Judge all outputs
    JUDGE_PROMPT=$(cat "$LIB_DIR/judge-prompt.md")
    SCENARIOS_CONTENT=$(cat "$AR_DIR/scenarios.yaml")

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

    SCORES_JSON=$(claude -p "$FULL_JUDGE_PROMPT" --output-format text --max-budget-usd 0.50 2>>"$LOG_FILE" || echo "{}")

    # Extract composite score
    RUN_SCORE=$(echo "$SCORES_JSON" | python3 -c "
import json, sys, yaml

try:
    scores = json.load(sys.stdin)
except:
    print('0')
    sys.exit(0)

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
    print(f'{total / weight_sum:.3f}')
else:
    print('0')
" 2>/dev/null || echo "0")

    echo "    Run $run score: $RUN_SCORE" | tee -a "$LOG_FILE"
    TOTAL_SCORE=$(echo "$TOTAL_SCORE + $RUN_SCORE" | bc -l)
    RUN_SCORES="$RUN_SCORES $RUN_SCORE"
  done

  # 7. Calculate average score
  AVG_SCORE=$(echo "$TOTAL_SCORE / $RUNS_PER" | bc -l | xargs printf '%.3f')
  BASELINE_SCORE=$(python3 -c "
import json
with open('$AR_DIR/baseline.json') as f:
    data = json.load(f)
print(f\"{data.get('score', 0):.3f}\")
")

  echo "  Avg score: $AVG_SCORE (baseline: $BASELINE_SCORE)" | tee -a "$LOG_FILE"

  # 8. Keep or revert
  IMPROVED=$(python3 -c "
avg = float('$AVG_SCORE')
baseline = float('$BASELINE_SCORE')
threshold = float('$THRESHOLD')
print('yes' if avg > baseline * (1 + threshold) else 'no')
")

  RESULT_FILE="$RESULTS_DIR/$(printf '%03d' "$i")"

  if [[ "$IMPROVED" == "yes" ]]; then
    echo "  >>> IMPROVEMENT! Keeping mutation." | tee -a "$LOG_FILE"
    ((IMPROVEMENTS++)) || true

    # Update baseline
    python3 -c "
import json
result = {
    'score': float('$AVG_SCORE'),
    'experiment': $i,
    'hypothesis': '$HYPOTHESIS',
    'run_scores': [float(x) for x in '$RUN_SCORES'.split()],
    'timestamp': '$(date -u +%Y-%m-%dT%H:%M:%SZ)'
}
with open('$AR_DIR/baseline.json', 'w') as f:
    json.dump(result, f, indent=2)
"

    # Save best variant
    cp "$SKILL_DIR/SKILL.md" "$AR_DIR/best.md"

    # Save result
    python3 -c "
import json
result = {
    'experiment': $i,
    'hypothesis': '$HYPOTHESIS',
    'avg_score': float('$AVG_SCORE'),
    'baseline_score': float('$BASELINE_SCORE'),
    'run_scores': [float(x) for x in '$RUN_SCORES'.split()],
    'status': 'improvement',
    'timestamp': '$(date -u +%Y-%m-%dT%H:%M:%SZ)'
}
with open('${RESULT_FILE}-improvement.json', 'w') as f:
    json.dump(result, f, indent=2)
"
  else
    echo "  No improvement. Reverting." | tee -a "$LOG_FILE"
    ((FAILURES++)) || true
    cp "$AR_DIR/.backup.md" "$SKILL_DIR/SKILL.md"

    python3 -c "
import json
result = {
    'experiment': $i,
    'hypothesis': '$HYPOTHESIS',
    'avg_score': float('$AVG_SCORE'),
    'baseline_score': float('$BASELINE_SCORE'),
    'run_scores': [float(x) for x in '$RUN_SCORES'.split()],
    'status': 'reverted',
    'timestamp': '$(date -u +%Y-%m-%dT%H:%M:%SZ)'
}
with open('${RESULT_FILE}-reverted.json', 'w') as f:
    json.dump(result, f, indent=2)
"
  fi
done

# --- Final report ---
echo "" | tee -a "$LOG_FILE"
echo "=== Autoresearch Complete ===" | tee -a "$LOG_FILE"
echo "Skill: $SKILL" | tee -a "$LOG_FILE"
echo "Experiments: $EXPERIMENTS" | tee -a "$LOG_FILE"
echo "Improvements: $IMPROVEMENTS" | tee -a "$LOG_FILE"
echo "No improvement: $FAILURES" | tee -a "$LOG_FILE"
echo "Errors: $ERRORS" | tee -a "$LOG_FILE"
echo "Improvement rate: $(echo "scale=1; $IMPROVEMENTS * 100 / $EXPERIMENTS" | bc)%" | tee -a "$LOG_FILE"
echo "Finished: $(date)" | tee -a "$LOG_FILE"

if [[ -f "$AR_DIR/best.md" ]]; then
  echo "" | tee -a "$LOG_FILE"
  echo "Best variant saved to: $AR_DIR/best.md" | tee -a "$LOG_FILE"
  echo "Review and apply manually: cp '$AR_DIR/best.md' '$SKILL_DIR/SKILL.md'" | tee -a "$LOG_FILE"
fi
