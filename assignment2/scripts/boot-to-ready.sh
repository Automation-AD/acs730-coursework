#!/usr/bin/env bash
set -euo pipefail

mode=${1:?usage: boot-to-ready.sh ansible|golden [ami-id]}
ami=${2:-}
root=$(cd "$(dirname "$0")/.." && pwd)
tf="terraform -chdir=$root/terraform"

$tf apply -input=false -auto-approve -var instance_count=0 >/dev/null

echo "Clock start: just before the terraform apply that launches one t3.micro"
echo "Clock stop: first HTTP 200 that returns the site title"
start=$(date +%s)

if [ "$mode" = golden ]; then
  $tf apply -input=false -auto-approve -var instance_count=0 -var golden_ami_id="$ami" >/dev/null
  ip=$($tf output -raw golden_public_ip)
else
  $tf apply -input=false -auto-approve -var instance_count=1 >/dev/null
  ip=$($tf output -json web_public_ips | python3 -c 'import json,sys;print(json.load(sys.stdin)[0])')
fi

(
  until curl -fsS -m 2 "http://$ip/" 2>/dev/null | grep -q "ACS730 Assignment 2"; do sleep 2; done
  date +%s > /tmp/a2-ready
) &
poll=$!

if [ "$mode" = ansible ]; then
  cd "$root/ansible"
  until ansible role_web -m ansible.builtin.ping 2>/dev/null | grep -q SUCCESS; do sleep 5; done
  ansible-playbook site.yml >&2
fi

wait $poll
echo "$mode boot-to-ready: $(( $(cat /tmp/a2-ready) - start )) seconds"
rm -f /tmp/a2-ready
