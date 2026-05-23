#!/usr/bin/env bash
# status.sh — Check the health of all deployed services.
set -euo pipefail

cd "$(dirname "$0")/../infra"
GATEWAY_IP=$(terraform output -raw api_gateway_public_ip)
ENGINE_IP=$(terraform output -raw engine_private_ip)
cd ..

SSH_OPTS="-o StrictHostKeyChecking=no -o ConnectTimeout=5"
JUMP="-J ubuntu@${GATEWAY_IP}"

echo "=== Service Status ==="
echo ""

echo "--- API Gateway (nginx) ---"
ssh $SSH_OPTS "ubuntu@${GATEWAY_IP}" "sudo systemctl is-active nginx && sudo systemctl status nginx --no-pager -l | tail -5"

echo ""
echo "--- iii Engine ---"
ssh $SSH_OPTS $JUMP "ubuntu@${ENGINE_IP}" "sudo systemctl is-active iii-engine && sudo journalctl -u iii-engine --no-pager -n 10"

echo ""
echo "--- Health endpoint ---"
curl -sk "https://${GATEWAY_IP}/health" | python3 -m json.tool || echo "Health check failed"

echo ""
echo "--- Smoke test (42 + 58) ---"
curl -sk -X POST "https://${GATEWAY_IP}/math/add-two-numbers" \
  -H "Content-Type: application/json" \
  -d '{"a": 42, "b": 58}' | python3 -m json.tool
