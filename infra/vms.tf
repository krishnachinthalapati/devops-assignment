locals {
  ssh_key_entry = "${var.ssh_user}:${file(var.ssh_pub_key_path)}"

  # Startup script shared by all VMs: installs iii CLI
  base_startup = <<-SCRIPT
    #!/bin/bash
    set -euo pipefail
    export DEBIAN_FRONTEND=noninteractive

    apt-get update -y
    apt-get install -y curl git nodejs npm python3 python3-pip

    # Install Node 20 LTS (iii needs >= 18)
    curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
    apt-get install -y nodejs

    # Install iii CLI globally
    npm install -g iii

    # Create working directory
    mkdir -p /opt/quickstart
  SCRIPT
}

# ── 1. API Gateway VM (public subnet, external IP) ───────────────────────────
resource "google_compute_instance" "api_gateway" {
  name         = "${var.prefix}-api-gateway"
  machine_type = var.machine_type
  zone         = var.zone
  tags         = ["api-gateway"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-11"
      size  = 20
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.public.id
    access_config {} # allocates an ephemeral public IP
  }

  metadata = {
    ssh-keys = local.ssh_key_entry
  }

  metadata_startup_script = <<-SCRIPT
    ${local.base_startup}
    apt-get install -y nginx openssl

    # Self-signed TLS cert (replace with Let's Encrypt in production)
    openssl req -x509 -newkey rsa:2048 \
      -keyout /etc/nginx/ssl.key \
      -out /etc/nginx/ssl.crt \
      -days 365 -nodes \
      -subj "/CN=api-gateway"

    chmod 600 /etc/nginx/ssl.key
  SCRIPT
}

# ── 2. iii Engine VM (private subnet) ────────────────────────────────────────
resource "google_compute_instance" "engine" {
  name         = "${var.prefix}-engine"
  machine_type = var.machine_type
  zone         = var.zone
  tags         = ["private-vm", "iii-engine"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-11"
      size  = 20
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.private.id
    # No access_config = no public IP
  }

  metadata = {
    ssh-keys = local.ssh_key_entry
  }

  metadata_startup_script = local.base_startup
}

# ── 3. caller-worker VM (private subnet) ─────────────────────────────────────
resource "google_compute_instance" "caller_worker" {
  name         = "${var.prefix}-caller-worker"
  machine_type = var.machine_type
  zone         = var.zone
  tags         = ["private-vm"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-11"
      size  = 20
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.private.id
  }

  metadata = {
    ssh-keys = local.ssh_key_entry
  }

  metadata_startup_script = local.base_startup
}

# ── 4. math-worker VM (private subnet) ───────────────────────────────────────
resource "google_compute_instance" "math_worker" {
  name         = "${var.prefix}-math-worker"
  machine_type = var.machine_type
  zone         = var.zone
  tags         = ["private-vm"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-11"
      size  = 20
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.private.id
  }

  metadata = {
    ssh-keys = local.ssh_key_entry
  }

  metadata_startup_script = <<-SCRIPT
    ${local.base_startup}
    apt-get install -y python3-pip
    pip3 install --break-system-packages websockets
  SCRIPT
}

# ── 5. state-worker VM (private subnet) ──────────────────────────────────────
resource "google_compute_instance" "state_worker" {
  name         = "${var.prefix}-state-worker"
  machine_type = var.machine_type
  zone         = var.zone
  tags         = ["private-vm"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-11"
      size  = 20
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.private.id
  }

  metadata = {
    ssh-keys = local.ssh_key_entry
  }

  metadata_startup_script = local.base_startup
}
