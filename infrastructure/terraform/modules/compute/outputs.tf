output "bastion_public_ip" {
  description = "Public IP of the bastion — the SSH jump host"
  value       = aws_instance.bastion.public_ip
}

output "control_plane_private_ips" {
  description = "Private IPs of the control plane nodes"
  value       = aws_instance.control_plane[*].private_ip
}

output "control_plane_instance_ids" {
  description = "Instance IDs of the control plane nodes"
  value       = aws_instance.control_plane[*].id
}

output "cicd_private_ip" {
  description = "Private IP of the Jenkins/SonarQube/Nexus host"
  value       = aws_instance.cicd.private_ip
}

output "worker_asg_name" {
  description = "Name of the worker Auto Scaling Group"
  value       = aws_autoscaling_group.worker.name
}
