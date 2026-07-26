#!/usr/bin/env bash
###############################################################################
# cost-report.sh — month-to-date spend for the platform, broken down by service.
#
#   ./cost-report.sh              # current month
#   ./cost-report.sh 2026-06-01 2026-07-01
#
# Cost Explorer data lags by up to 24 hours, so today's number is always an
# underestimate. Use it for trends, not for reconciliation.
###############################################################################
set -euo pipefail

START="${1:-$(date -u +%Y-%m-01)}"
END="${2:-$(date -u +%Y-%m-%d)}"

echo "iVolve platform spend, $START to $END"
echo

aws ce get-cost-and-usage \
    --time-period "Start=$START,End=$END" \
    --granularity MONTHLY \
    --metrics UnblendedCost \
    --group-by Type=DIMENSION,Key=SERVICE \
    --filter '{"Tags":{"Key":"Project","Values":["ivolve"]}}' \
    --query 'ResultsByTime[0].Groups[?Metrics.UnblendedCost.Amount>`1`]' \
    --output json \
| jq -r '.[] | "\(.Keys[0])|\(.Metrics.UnblendedCost.Amount|tonumber|.*100|round/100)"' \
| sort -t'|' -k2 -rn \
| awk -F'|' '{printf "  %-40s $%8.2f\n", $1, $2; total+=$2} END {printf "\n  %-40s $%8.2f\n", "TOTAL", total}'

echo
echo "Untagged resources are excluded — if the total looks low, check tag coverage:"
echo "  aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=ivolve"
