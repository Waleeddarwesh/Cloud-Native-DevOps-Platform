output "bastion_sg_id" {
  description = "Security group of the bastion host"
  value       = aws_security_group.bastion.id
}

output "control_plane_sg_id" {
  description = "Security group of the kubeadm control plane nodes"
  value       = aws_security_group.control_plane.id
}

output "worker_sg_id" {
  description = "Security group of the kubeadm worker nodes"
  value       = aws_security_group.worker.id
}

output "cicd_sg_id" {
  description = "Security group of Jenkins, SonarQube and Nexus"
  value       = aws_security_group.cicd.id
}

output "database_sg_id" {
  description = "Security group of the RDS instance"
  value       = aws_security_group.database.id
}
