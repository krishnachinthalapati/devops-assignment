output "api_gateway_public_ip" {
  description = "Public IP of the API gateway — use this in curl commands"
  value       = google_compute_instance.api_gateway.network_interface[0].access_config[0].nat_ip
}

output "engine_private_ip" {
  description = "Private IP of the iii engine VM"
  value       = google_compute_instance.engine.network_interface[0].network_ip
}

output "caller_worker_private_ip" {
  value = google_compute_instance.caller_worker.network_interface[0].network_ip
}

output "math_worker_private_ip" {
  value = google_compute_instance.math_worker.network_interface[0].network_ip
}

output "state_worker_private_ip" {
  value = google_compute_instance.state_worker.network_interface[0].network_ip
}

output "ssh_gateway_command" {
  description = "SSH into the API gateway"
  value       = "ssh ubuntu@${google_compute_instance.api_gateway.network_interface[0].access_config[0].nat_ip}"
}

output "ssh_engine_via_gateway" {
  description = "SSH into the engine VM via the gateway as a jump host"
  value       = "ssh -J ubuntu@${google_compute_instance.api_gateway.network_interface[0].access_config[0].nat_ip} ubuntu@${google_compute_instance.engine.network_interface[0].network_ip}"
}
