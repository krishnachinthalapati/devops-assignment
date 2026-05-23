terraform {
  required_version = ">= 1.5"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

# ── VPC ──────────────────────────────────────────────────────────────────────
resource "google_compute_network" "vpc" {
  name                    = "${var.prefix}-vpc"
  auto_create_subnetworks = false
}

# Public subnet — only the API gateway lives here
resource "google_compute_subnetwork" "public" {
  name          = "${var.prefix}-public"
  ip_cidr_range = "10.0.1.0/24"
  region        = var.region
  network       = google_compute_network.vpc.id
}

# Private subnet — engine + workers, no public IPs
resource "google_compute_subnetwork" "private" {
  name                     = "${var.prefix}-private"
  ip_cidr_range            = "10.0.2.0/24"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  private_ip_google_access = true
}

# ── Cloud NAT (lets private VMs reach the internet for apt/npm) ───────────────
resource "google_compute_router" "router" {
  name    = "${var.prefix}-router"
  region  = var.region
  network = google_compute_network.vpc.id
}

resource "google_compute_router_nat" "nat" {
  name                               = "${var.prefix}-nat"
  router                             = google_compute_router.router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  subnetwork {
    name                    = google_compute_subnetwork.private.id
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }
}

# ── Firewall rules ────────────────────────────────────────────────────────────

# Allow HTTPS (443) and SSH (22) to API gateway from anywhere
resource "google_compute_firewall" "allow_public_ingress" {
  name    = "${var.prefix}-allow-public-ingress"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    ports    = ["22", "443", "80"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["api-gateway"]
}

# Allow all traffic within the private subnet (RPC, WebSocket, HTTP)
resource "google_compute_firewall" "allow_internal" {
  name    = "${var.prefix}-allow-internal"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    ports    = ["0-65535"]
  }
  allow {
    protocol = "udp"
    ports    = ["0-65535"]
  }
  allow {
    protocol = "icmp"
  }

  source_ranges = ["10.0.1.0/24", "10.0.2.0/24"]
}

# Allow API gateway to reach private subnet on specific ports
resource "google_compute_firewall" "allow_gateway_to_private" {
  name    = "${var.prefix}-gw-to-private"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    # 49134 = iii engine WebSocket, 3111 = iii HTTP worker
    ports = ["49134", "3111"]
  }

  source_tags = ["api-gateway"]
  target_tags = ["iii-engine"]
}

# Deny all other ingress to private VMs (explicit deny)
resource "google_compute_firewall" "deny_private_external" {
  name      = "${var.prefix}-deny-private-external"
  network   = google_compute_network.vpc.id
  priority  = 1000
  direction = "INGRESS"

  deny {
    protocol = "all"
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["private-vm"]
}
