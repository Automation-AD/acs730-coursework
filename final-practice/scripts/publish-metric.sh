#!/usr/bin/env bash
set -uo pipefail

while true; do
  if count=$(kubectl -n acs730-final get deployment acs730-web -o jsonpath='{.status.unavailableReplicas}'); then
    aws cloudwatch put-metric-data --namespace ACS730/FinalPractice --metric-name UnavailableReplicas \
      --dimensions Deployment=acs730-web --value "${count:-0}"
  fi
  sleep 60
done
