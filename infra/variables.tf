variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "GCP zone"
  type        = string
  default     = "us-central1-a"
}

variable "prefix" {
  description = "Resource name prefix"
  type        = string
  default     = "iii-slm"
}

variable "ssh_user" {
  description = "SSH username to provision on VMs"
  type        = string
  default     = "ubuntu"
}

variable "ssh_pub_key_path" {
  description = "Path to your SSH public key file"
  type        = string
  default     = "~/.ssh/id_rsa.pub"
}

variable "machine_type" {
  description = "GCE machine type for all VMs"
  type        = string
  default     = "e2-micro"
}
