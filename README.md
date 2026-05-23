# iii Quickstart — Multi-VM Deployment on GCP

Deploys the [iii quickstart](https://iii.dev/docs/quickstart) SLM across five GCP VMs in a private subnet, wired together over WebSocket RPC, and exposed through an nginx API gateway.

---

## Architecture

```
                        ┌──────────────────────────────────────────────────────────┐
                        │                   GCP VPC (10.0.0.0/16)                  │
                        │                                                           │
  Internet              │  ┌────────────────────────────────────────────────────┐  │
     │                  │  │  Public Subnet  10.0.1.0/24                        │  │
     │  HTTPS :443      │  │                                                    │  │
     └──────────────────┼──►  VM: api-gateway                                  │  │
                        │  │  nginx — TLS termination + rate limiting           │  │
                        │  │  Firewall: :443/:80/:22 open from 0.0.0.0/0        │  │
                        │  └───────────────────┬────────────────────────────────┘  │
                        │                      │ proxy_pass :3111 (HTTP worker)    │
                        │  ┌───────────────────▼────────────────────────────────┐  │
                        │  │  Private Subnet  10.0.2.0/24                       │  │
                        │  │  No public IPs — outbound only via Cloud NAT        │  │
                        │  │                                                    │  │
                        │  │   ┌──────────────────────────────────────────┐     │  │
                        │  │   │  VM: iii-engine  ws://...:49134          │     │  │
                        │  │   │  WebSocket broker — routes all RPC calls │     │  │
                        │  │   └──────┬────────────────┬───────────┬──────┘     │  │
                        │  │    WS RPC│          WS RPC│     WS RPC│            │  │
                        │  │  ┌───────▼──────┐  ┌──────▼─────┐ ┌──▼─────────┐  │  │
                        │  │  │caller-worker │  │math-worker │ │state-worker│  │  │
                        │  │  │  TypeScript  │  │   Python   │ │  iii-state │  │  │
                        │  │  │math::add_two │  │ math::add  │ │  KV store  │  │  │
                        │  │  │  _numbers    │  │ (SLM core) │ │            │  │  │
                        │  │  └──────────────┘  └────────────┘ └────────────┘  │  │
                        │  └────────────────────────────────────────────────────┘  │
                        └──────────────────────────────────────────────────────────┘
```

### RPC call flow for `POST /math/add-two-numbers`

```
curl → nginx (api-gateway)
         → iii-http worker (:3111 on engine)
           → http::add_two_numbers   [caller-worker, TypeScript]
             → math::add_two_numbers [caller-worker, TypeScript]
               → math::add           [math-worker, Python SLM]
                 → state::get / state::set  [state-worker]
               <- { c, running_total }
curl <- { "c": 100, "running_total": 100 }
```

---

## Prerequisites

- [Terraform](https://developer.hashicorp.com/terraform/downloads) >= 1.5
- [gcloud CLI](https://cloud.google.com/sdk/docs/install) authenticated (`gcloud auth login`)
- SSH key pair at `~/.ssh/id_rsa` / `~/.ssh/id_rsa.pub`
- A GCP project with billing enabled

Enable required GCP APIs:
```bash
gcloud services enable compute.googleapis.com
```

---

## Deploy from scratch

### 1. Clone and configure

```bash
git clone https://github.com/krishnachinthalapati/devops-assignment && cd devops-assignment

cp infra/terraform.tfvars.example infra/terraform.tfvars
# Edit infra/terraform.tfvars — set your project_id
```

### 2. Provision infrastructure

```bash
cd infra
terraform init
terraform plan
terraform apply
```

Creates: 1 VPC, public + private subnets, Cloud Router + NAT, 5 firewall rules, 5 `e2-micro` VMs.

### 3. Deploy workers

```bash
cd ..
bash scripts/deploy.sh
```

SSHes into each VM (using the gateway as a jump host for private VMs), copies worker code, installs dependencies, and starts systemd services.

### 4. Test

```bash
GATEWAY=$(cd infra && terraform output -raw api_gateway_public_ip)

curl -k -X POST "https://${GATEWAY}/math/add-two-numbers" \
  -H "Content-Type: application/json" \
  -d '{"a": 42, "b": 58}'
```

Expected response:
```json
{"c": 100, "running_total": 100}
```

---

## API Reference

### `POST /math/add-two-numbers`

**Request body:**
```json
{ "a": 42, "b": 58 }
```

**Response `200 OK`:**
```json
{ "c": 100, "running_total": 100 }
```
`running_total` is cumulative across all calls, persisted in the state worker.

**Response `400 Bad Request`:**
```json
{ "error": "Both \"a\" and \"b\" must be numbers." }
```

### `GET /health`
```bash
curl -k https://<GATEWAY_IP>/health
# {"status":"ok","worker":"caller-worker"}
```

---

## Tear down

```bash
bash scripts/teardown.sh
# or: cd infra && terraform destroy
```

---

## Repo structure

```
.
├── infra/
│   ├── main.tf                   # VPC, subnets, firewall, Cloud NAT
│   ├── vms.tf                    # 5 GCE instances
│   ├── variables.tf
│   ├── outputs.tf
│   └── terraform.tfvars.example
├── workers/
│   ├── math-worker/
│   │   ├── math_worker.py        # Python SLM worker
│   │   └── requirements.txt
│   └── caller-worker/
│       ├── src/worker.ts         # TypeScript RPC + HTTP worker
│       ├── package.json
│       └── tsconfig.json
├── scripts/
│   ├── deploy.sh                 # Bootstrap all 5 VMs end-to-end
│   ├── teardown.sh               # Destroy all resources
│   ├── status.sh                 # Health check all services
│   ├── config.yaml               # iii engine config
│   ├── nginx/api-gateway.conf    # nginx TLS reverse proxy
│   └── systemd/                  # systemd unit files for each worker
└── README.md
```

---

## Debugging

**SSH into a private VM** (jump through the gateway):
```bash
GATEWAY=$(cd infra && terraform output -raw api_gateway_public_ip)
ENGINE=$(cd infra && terraform output -raw engine_private_ip)
ssh -J ubuntu@${GATEWAY} ubuntu@${ENGINE}
```

**Check service logs:**
```bash
sudo journalctl -u iii-engine -f
sudo journalctl -u iii-math-worker -f
sudo journalctl -u iii-caller-worker -f
```

**nginx logs on api-gateway:**
```bash
sudo tail -f /var/log/nginx/error.log
```

---

## Production hardening

Things I would address before putting this in production:

1. **TLS certificates** — Replace the self-signed cert with Let's Encrypt (Certbot) or GCP Certificate Manager. The `-k` curl flag is only acceptable for local testing.

2. **IAM over SSH keys** — Use GCP OS Login + IAM roles instead of baked-in SSH public keys. Access is revoked by revoking IAM, not hunting down key files.

3. **Secret management** — Pull any credentials from GCP Secret Manager at startup, not from environment variables in systemd unit files.

4. **VPC flow logs + alerting** — Enable flow logs on both subnets, set up uptime checks on `/health`, and alert on worker restart events.

5. **Stricter firewall rules** — Lock the internal subnet firewall down to exactly `:49134` (WebSocket) and `:3111` (HTTP) rather than all ports between all VMs.

6. **HTTPS Load Balancer** — Put a GCP HTTPS Load Balancer in front of the api-gateway for DDoS protection via Cloud Armor, managed TLS, and horizontal scaling.

7. **Pinned dependencies** — Use `npm ci` and pinned pip versions (`==x.y.z`) so deploys are reproducible and not broken by upstream releases.

---

## What changes with a 100x larger model

1. **GPU instances required** — `e2-micro` is completely out. You'd need `a2-highgpu-1g` (A100) or at minimum `n1-standard-8 + nvidia-tesla-t4`. Multiple GPUs for tensor parallelism at 70B+ scale.

2. **Managed inference endpoint** — The Python worker becomes a thin client. The heavy lifting moves to Vertex AI Prediction or a dedicated inference server (vLLM, TGI) that handles model loading, batching, and KV-cache management.

3. **Async request queue** — Inference takes seconds per request. The synchronous RPC chain breaks down. Replace it with Cloud Pub/Sub or SQS: the HTTP worker enqueues the job and returns a request ID; clients poll a separate endpoint for the result.

4. **Autoscaling** — Attach a Managed Instance Group to the GPU inference nodes with GPU utilization autoscaling so you're not paying for idle A100 hours overnight.

5. **Quantization** — INT8/INT4 quantization (bitsandbytes, GPTQ) lets a 70B model fit on fewer GPUs and cuts inference latency roughly in half, at minimal quality cost.
