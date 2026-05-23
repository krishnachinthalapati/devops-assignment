#!/usr/bin/env bash
# deploy.sh — Bootstrap all 5 VMs after Terraform provisions them.
#
# Usage:
#   cd infra && terraform apply
#   cd .. && bash scripts/deploy.sh
#
# Prerequisites: terraform, gcloud, ssh key at ~/.ssh/id_rsa

set -euo pipefail

# ── Read outputs from Terraform ───────────────────────────────────────────────
cd "$(dirname "$0")/../infra"

GATEWAY_IP=$(terraform output -raw api_gateway_public_ip)
ENGINE_IP=$(terraform output -raw engine_private_ip)
CALLER_IP=$(terraform output -raw caller_worker_private_ip)
MATH_IP=$(terraform output -raw math_worker_private_ip)
STATE_IP=$(terraform output -raw state_worker_private_ip)

cd ..

echo "================================================"
echo "  Deploying iii quickstart across VMs"
echo "  Gateway : $GATEWAY_IP (public)"
echo "  Engine  : $ENGINE_IP (private)"
echo "  Caller  : $CALLER_IP (private)"
echo "  Math    : $MATH_IP   (private)"
echo "  State   : $STATE_IP  (private)"
echo "================================================"

SSH_OPTS="-o StrictHostKeyChecking=no -o ConnectTimeout=10"
JUMP="-J ubuntu@${GATEWAY_IP}"

# Helper: run commands on a private VM via the gateway jump host
ssh_private() {
  local ip=$1; shift
  ssh $SSH_OPTS $JUMP "ubuntu@${ip}" "$@"
}

# Helper: copy a file to a private VM via the gateway jump host
scp_private() {
  local src=$1 ip=$2 dst=$3
  scp $SSH_OPTS -o "ProxyJump ubuntu@${GATEWAY_IP}" "$src" "ubuntu@${ip}:${dst}"
}

# Wait for a VM to become SSH-reachable
wait_for_ssh() {
  local ip=$1 label=$2 via_jump=${3:-true}
  echo -n "Waiting for $label..."
  for i in $(seq 1 30); do
    if [ "$via_jump" = "true" ]; then
      ssh $SSH_OPTS $JUMP "ubuntu@${ip}" "echo ok" &>/dev/null && break
    else
      ssh $SSH_OPTS "ubuntu@${ip}" "echo ok" &>/dev/null && break
    fi
    echo -n "."
    sleep 5
  done
  echo " ready!"
}

# ── Wait for all VMs ──────────────────────────────────────────────────────────
wait_for_ssh "$GATEWAY_IP" "api-gateway" false
wait_for_ssh "$ENGINE_IP"  "iii-engine"  true
wait_for_ssh "$CALLER_IP"  "caller"      true
wait_for_ssh "$MATH_IP"    "math"        true
wait_for_ssh "$STATE_IP"   "state"       true

# ── 1. Engine VM ──────────────────────────────────────────────────────────────
echo ""
echo "-> Deploying iii engine..."
scp $SSH_OPTS scripts/systemd/iii-engine.service "ubuntu@${GATEWAY_IP}:/tmp/iii-engine.service"

ssh_private "$ENGINE_IP" bash -s << ENDSSH
  set -euo pipefail
  sudo mkdir -p /opt/quickstart
  sudo chown ubuntu:ubuntu /opt/quickstart
  cd /opt/quickstart

  if [ ! -d ".iii" ]; then
    iii project init quickstart --template quickstart
  fi

  cat > /opt/quickstart/config.yaml << 'CONFIG'
engine:
  host: "0.0.0.0"
  port: 49134
  log_level: info
CONFIG

  sudo cp /tmp/iii-engine.service /etc/systemd/system/iii-engine.service
  sudo systemctl daemon-reload
  sudo systemctl enable iii-engine
  sudo systemctl restart iii-engine
  echo "Engine service started"
ENDSSH
echo "   OK: Engine deployed"

# ── 2. State worker VM ────────────────────────────────────────────────────────
echo ""
echo "-> Deploying state worker..."
sed "s/ENGINE_PRIVATE_IP/${ENGINE_IP}/g" scripts/systemd/iii-state-worker.service > /tmp/iii-state-worker.service
scp $SSH_OPTS /tmp/iii-state-worker.service "ubuntu@${GATEWAY_IP}:/tmp/iii-state-worker.service"

ssh_private "$STATE_IP" bash -s << ENDSSH
  set -euo pipefail
  sudo mkdir -p /opt/quickstart
  sudo chown ubuntu:ubuntu /opt/quickstart
  sudo cp /tmp/iii-state-worker.service /etc/systemd/system/iii-state-worker.service
  sudo systemctl daemon-reload
  sudo systemctl enable iii-state-worker
  sudo systemctl restart iii-state-worker
  echo "State worker started"
ENDSSH
echo "   OK: State worker deployed"

# ── 3. Math worker VM ─────────────────────────────────────────────────────────
echo ""
echo "-> Deploying math worker (Python)..."
sed "s/ENGINE_PRIVATE_IP/${ENGINE_IP}/g" scripts/systemd/iii-math-worker.service > /tmp/iii-math-worker.service

scp $SSH_OPTS workers/math-worker/math_worker.py    "ubuntu@${GATEWAY_IP}:/tmp/math_worker.py"
scp $SSH_OPTS workers/math-worker/requirements.txt  "ubuntu@${GATEWAY_IP}:/tmp/requirements.txt"
scp $SSH_OPTS /tmp/iii-math-worker.service           "ubuntu@${GATEWAY_IP}:/tmp/iii-math-worker.service"

ssh_private "$MATH_IP" bash -s << ENDSSH
  set -euo pipefail
  sudo mkdir -p /opt/quickstart/workers/math-worker
  sudo chown -R ubuntu:ubuntu /opt/quickstart
  cp /tmp/math_worker.py   /opt/quickstart/workers/math-worker/
  cp /tmp/requirements.txt /opt/quickstart/workers/math-worker/
  pip3 install -r /opt/quickstart/workers/math-worker/requirements.txt --break-system-packages
  sudo cp /tmp/iii-math-worker.service /etc/systemd/system/iii-math-worker.service
  sudo systemctl daemon-reload
  sudo systemctl enable iii-math-worker
  sudo systemctl restart iii-math-worker
  echo "Math worker started"
ENDSSH
echo "   OK: Math worker deployed"

# ── 4. Caller worker VM ───────────────────────────────────────────────────────
echo ""
echo "-> Deploying caller worker (TypeScript)..."
sed "s/ENGINE_PRIVATE_IP/${ENGINE_IP}/g" scripts/systemd/iii-caller-worker.service > /tmp/iii-caller-worker.service

scp $SSH_OPTS workers/caller-worker/src/worker.ts   "ubuntu@${GATEWAY_IP}:/tmp/worker.ts"
scp $SSH_OPTS workers/caller-worker/package.json    "ubuntu@${GATEWAY_IP}:/tmp/package.json"
scp $SSH_OPTS workers/caller-worker/tsconfig.json   "ubuntu@${GATEWAY_IP}:/tmp/tsconfig.json"
scp $SSH_OPTS /tmp/iii-caller-worker.service         "ubuntu@${GATEWAY_IP}:/tmp/iii-caller-worker.service"

ssh_private "$CALLER_IP" bash -s << ENDSSH
  set -euo pipefail
  sudo mkdir -p /opt/quickstart/workers/caller-worker/src
  sudo chown -R ubuntu:ubuntu /opt/quickstart
  cp /tmp/worker.ts     /opt/quickstart/workers/caller-worker/src/
  cp /tmp/package.json  /opt/quickstart/workers/caller-worker/
  cp /tmp/tsconfig.json /opt/quickstart/workers/caller-worker/
  cd /opt/quickstart/workers/caller-worker
  npm install
  npm run build
  sudo cp /tmp/iii-caller-worker.service /etc/systemd/system/iii-caller-worker.service
  sudo systemctl daemon-reload
  sudo systemctl enable iii-caller-worker
  sudo systemctl restart iii-caller-worker
  echo "Caller worker started"
ENDSSH
echo "   OK: Caller worker deployed"

# ── 5. API Gateway VM ────────────────────────────────────────────────────────
echo ""
echo "-> Deploying API gateway (nginx)..."
sed "s/ENGINE_PRIVATE_IP/${ENGINE_IP}/g" scripts/nginx/api-gateway.conf \
  | ssh $SSH_OPTS "ubuntu@${GATEWAY_IP}" "sudo tee /etc/nginx/sites-available/api-gateway.conf > /dev/null"

ssh $SSH_OPTS "ubuntu@${GATEWAY_IP}" bash -s << ENDSSH
  set -euo pipefail
  sudo ln -sf /etc/nginx/sites-available/api-gateway.conf \
               /etc/nginx/sites-enabled/api-gateway.conf
  sudo rm -f /etc/nginx/sites-enabled/default
  sudo nginx -t
  sudo systemctl enable nginx
  sudo systemctl reload nginx
  echo "nginx reloaded"
ENDSSH
echo "   OK: API gateway deployed"

# ── Smoke test ────────────────────────────────────────────────────────────────
echo ""
echo "-> Running smoke test..."
sleep 5
RESP=$(curl -sk -X POST "https://${GATEWAY_IP}/math/add-two-numbers" \
  -H "Content-Type: application/json" \
  -d '{"a": 42, "b": 58}')
echo "   Response: $RESP"

# ── Done ──────────────────────────────────────────────────────────────────────
echo ""
echo "================================================"
echo "  Deployment complete!"
echo ""
echo "  curl -k -X POST https://${GATEWAY_IP}/math/add-two-numbers \\"
echo "    -H 'Content-Type: application/json' \\"
echo "    -d '{\"a\": 42, \"b\": 58}'"
echo ""
echo "  Expected: {\"c\":100,\"running_total\":100}"
echo "================================================"
