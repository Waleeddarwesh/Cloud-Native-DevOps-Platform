output "vpc_id" {
  value = module.network.vpc_id
}

output "bastion_public_ip" {
  value = module.compute.bastion_public_ip
}

output "control_plane_private_ips" {
  value = module.compute.control_plane_private_ips
}

output "cicd_private_ip" {
  value = module.compute.cicd_private_ip
}

output "application_url" {
  value = "https://${var.app_subdomain}"
}

output "ecr_repository_urls" {
  value = module.registry.repository_urls
}

output "database_endpoint" {
  value = module.database.endpoint
}

output "database_credentials_secret" {
  value = module.database.credentials_secret_arn
}

output "artifacts_bucket" {
  value = module.storage.artifacts_bucket_name
}
