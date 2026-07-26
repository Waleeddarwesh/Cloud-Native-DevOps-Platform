output "vpc_id" {
  value = module.network.vpc_id
}

output "bastion_public_ip" {
  description = "SSH jump host — the only publicly reachable instance"
  value       = module.compute.bastion_public_ip
}

output "control_plane_private_ips" {
  value = module.compute.control_plane_private_ips
}

output "cicd_private_ip" {
  value = module.compute.cicd_private_ip
}

output "apiserver_endpoint" {
  description = "controlPlaneEndpoint value for kubeadm-config.yaml"
  value       = module.load_balancer.apiserver_endpoint
}

output "application_url" {
  value = "https://${module.dns.app_fqdn}"
}

output "ecr_repository_urls" {
  value = module.registry.repository_urls
}

output "database_endpoint" {
  value = module.database.endpoint
}

output "database_credentials_secret" {
  description = "Read the RDS master credentials from this Secrets Manager entry"
  value       = module.database.credentials_secret_arn
}

output "artifacts_bucket" {
  value = module.storage.artifacts_bucket_name
}

output "backup_vault" {
  value = module.backup.vault_name
}

output "alerts_topic_arn" {
  value = module.observability.sns_topic_arn
}

# Consumed by scripts/generate-ansible-inventory.sh to build the SSH proxy chain.
output "ansible_bastion_command" {
  value = "ssh -J ubuntu@${module.compute.bastion_public_ip} ubuntu@<node-private-ip>"
}
