#!/usr/bin/env bash
# teardown.sh — Destroy all cloud resources created by Terraform.
set -euo pipefail

echo "WARNING: This will destroy ALL iii-slm cloud resources."
read -rp "Type 'yes' to confirm: " confirm
[ "$confirm" = "yes" ] || { echo "Aborted."; exit 1; }

cd "$(dirname "$0")/../infra"
terraform destroy -auto-approve
echo "All resources destroyed."
