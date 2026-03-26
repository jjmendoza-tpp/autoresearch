#!/bin/bash
# report.sh — Generate a summary report from autoresearch results
# Usage: ./report.sh <skill-name>

set -euo pipefail

SKILL="$1"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILLS_DIR="$(dirname "$(dirname "$SCRIPT_DIR")")"
AR_DIR="$SKILLS_DIR/$SKILL/autoresearch"
RESULTS_DIR="$AR_DIR/results"

if [[ ! -d "$RESULTS_DIR" ]] || [[ -z "$(ls -A "$RESULTS_DIR" 2>/dev/null)" ]]; then
  echo "No results found for skill: $SKILL"
  exit 0
fi

echo "# Autoresearch Report: $SKILL"
echo ""
echo "Generated: $(date)"
echo ""

# Count results
TOTAL=$(ls "$RESULTS_DIR"/*.json 2>/dev/null | wc -l | tr -d ' ')
IMPROVEMENTS=$(ls "$RESULTS_DIR"/*-improvement.json 2>/dev/null | wc -l | tr -d ' ')
REVERTED=$(ls "$RESULTS_DIR"/*-reverted.json 2>/dev/null | wc -l | tr -d ' ')

echo "## Summary"
echo ""
echo "| Metric | Value |"
echo "|---|---|"
echo "| Total experiments | $TOTAL |"
echo "| Improvements | $IMPROVEMENTS |"
echo "| Reverted | $REVERTED |"
if [[ "$TOTAL" -gt 0 ]]; then
  RATE=$(echo "scale=1; $IMPROVEMENTS * 100 / $TOTAL" | bc)
  echo "| Improvement rate | ${RATE}% |"
fi
echo ""

# Current baseline
if [[ -f "$AR_DIR/baseline.json" ]]; then
  BASELINE_SCORE=$(python3 -c "
import json
with open('$AR_DIR/baseline.json') as f:
    data = json.load(f)
print(f\"{data.get('score', 0):.3f}\")
")
  echo "## Current Baseline"
  echo ""
  echo "Score: **$BASELINE_SCORE**/5.0"
  echo ""
fi

# List improvements chronologically
if [[ "$IMPROVEMENTS" -gt 0 ]]; then
  echo "## Improvements Found"
  echo ""
  echo "| # | Hypothesis | Score | Delta |"
  echo "|---|---|---|---|"
  for f in $(ls "$RESULTS_DIR"/*-improvement.json 2>/dev/null | sort); do
    python3 -c "
import json
with open('$f') as fp:
    data = json.load(fp)
exp = data.get('experiment', '?')
hyp = data.get('hypothesis', '?')
score = data.get('avg_score', 0)
baseline = data.get('baseline_score', 0)
delta = score - baseline
print(f'| {exp} | {hyp} | {score:.3f} | +{delta:.3f} |')
"
  done
  echo ""
fi

# Best variant info
if [[ -f "$AR_DIR/best.md" ]]; then
  echo "## Best Variant"
  echo ""
  echo "Saved at: \`$AR_DIR/best.md\`"
  echo ""
  echo "To apply: \`cp '$AR_DIR/best.md' '$SKILLS_DIR/$SKILL/SKILL.md'\`"
  echo ""

  # Show diff summary
  if command -v diff &>/dev/null && [[ -f "$SKILLS_DIR/$SKILL/SKILL.md" ]]; then
    DIFF_LINES=$(diff "$SKILLS_DIR/$SKILL/SKILL.md" "$AR_DIR/best.md" | wc -l | tr -d ' ')
    echo "Diff from original: $DIFF_LINES lines changed"
  fi
fi
