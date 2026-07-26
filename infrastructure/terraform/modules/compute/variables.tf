variable "name_prefix" {
  description = "Prefix applied to every resource name"
  type        = string
}

variable "cluster_name" {
  description = "Kubernetes cluster name"
  type        = string
  default     = "ivolve"
}

variable "kubernetes_version" {
  description = "kubeadm/kubelet/kubectl version to install, e.g. 1.30.4"
  type        = string
  default     = "1.30.4"
}

variable "containerd_version" {
  description = "containerd release installed as the CRI runtime"
  type        = string
  default     = "1.7.18"
}

variable "key_pair_name" {
  description = "Existing EC2 key pair used for break-glass SSH via the bastion"
  type        = string
}

variable "public_subnet_ids" {
  description = "Public subnets (bastion)"
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "Private subnets (control plane, workers, CI/CD)"
  type        = list(string)
}

variable "bastion_sg_id" {
  type        = string
  description = "Bastion security group"
}

variable "control_plane_sg_id" {
  type        = string
  description = "Control plane security group"
}

variable "worker_sg_id" {
  type        = string
  description = "Worker security group"
}

variable "cicd_sg_id" {
  type        = string
  description = "CI/CD tooling security group"
}

variable "node_instance_profile_name" {
  type        = string
  description = "IAM instance profile attached to Kubernetes nodes"
}

variable "cicd_instance_profile_name" {
  type        = string
  description = "IAM instance profile attached to the CI/CD host"
}

# ------------------------------------------------------------ sizing knobs
variable "bastion_instance_type" {
  type    = string
  default = "t3.micro"
}

variable "control_plane_instance_type" {
  type    = string
  default = "t3.medium"
}

variable "worker_instance_type" {
  type    = string
  default = "t3.large"
}

variable "cicd_instance_type" {
  type    = string
  default = "t3.large"
}

variable "control_plane_count" {
  description = "Number of control plane nodes. Use 3 in production for etcd quorum."
  type        = number
  default     = 1

  validation {
    condition     = var.control_plane_count % 2 == 1
    error_message = "etcd requires an odd number of control plane members (1, 3 or 5)."
  }
}

variable "control_plane_disk_gb" {
  type    = number
  default = 50
}

variable "worker_disk_gb" {
  type    = number
  default = 100
}

variable "cicd_disk_gb" {
  type    = number
  default = 100
}

variable "worker_min_size" {
  type    = number
  default = 2
}

variable "worker_max_size" {
  type    = number
  default = 6
}

variable "worker_desired_capacity" {
  type    = number
  default = 2
}

variable "worker_cpu_target" {
  description = "Average ASG CPU percentage the scaling policy tracks"
  type        = number
  default     = 70
}

variable "tags" {
  type    = map(string)
  default = {}
}
