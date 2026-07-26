# Ansible

Configuration management for every host Terraform creates. Terraform builds the
boxes; Ansible makes them a platform.

## Layout

```
ansible/
├── ansible.cfg
├── requirements.yml            # collections (amazon.aws, kubernetes.core, ...)
├── inventories/
│   ├── aws_ec2.yml             # dynamic inventory, driven by EC2 tags
│   └── static/hosts.ini        # fallback for lab / on-prem clusters
├── group_vars/
│   ├── all.yml                 # versions, CIDRs, ports
│   └── vault.yml               # secrets, ansible-vault encrypted (gitignored)
├── playbooks/
│   ├── site.yml                # everything, in order
│   ├── 00-baseline.yml         # hardening, patching, time sync
│   ├── 10-kubernetes-cluster.yml
│   ├── 20-cluster-addons.yml   # storage, ingress-nginx, cert-manager
│   ├── 30-cicd-stack.yml       # Jenkins, SonarQube, Nexus, Trivy
│   ├── 40-monitoring.yml       # kube-prometheus-stack
│   ├── 50-gitops.yml           # ArgoCD + root application
│   └── 90-cluster-upgrade.yml  # rolling kubeadm upgrade
└── roles/
    ├── common/                 # baseline every host gets
    ├── containerd/             # CRI runtime + kernel prerequisites
    ├── kubernetes-common/      # kubeadm, kubelet, kubectl (version-pinned)
    ├── control-plane/          # kubeadm init, audit policy, join tokens
    ├── worker-node/            # kubeadm join, node labels
    ├── calico/                 # CNI with NetworkPolicy enforcement
    ├── helm/
    ├── jenkins-controller/     # JCasC, pinned plugins, RBAC
    ├── jenkins-agent/
    ├── sonarqube/              # + the quality gate definition
    ├── nexus/
    ├── trivy/
    └── monitoring/
```

## Running it

```bash
ansible-galaxy collection install -r requirements.yml

# Dynamic inventory reaches private nodes through the bastion.
export IVOLVE_BASTION_IP=$(cd ../terraform/environments/prod && terraform output -raw bastion_public_ip)

ansible-inventory --graph                       # confirm discovery worked
ansible all -m ping                             # confirm connectivity

ansible-playbook playbooks/site.yml --check     # dry run first
ansible-playbook playbooks/site.yml
```

Individual stages:

```bash
ansible-playbook playbooks/site.yml --tags kubernetes
ansible-playbook playbooks/site.yml --tags jenkins
ansible-playbook playbooks/site.yml --tags monitoring
```

## Secrets

```bash
cp group_vars/vault.yml.example group_vars/vault.yml
# fill in the values, then:
ansible-vault encrypt group_vars/vault.yml
```

`.vault_pass` is gitignored. In CI the password comes from AWS Secrets Manager
and is never written to disk.

## Conventions

| Rule | Why |
|------|-----|
| Every role is idempotent | a second run must be a no-op, or you cannot trust it |
| Package versions come from `group_vars/all.yml` | one place to bump, no drift between hosts |
| Control plane plays use `serial: 1` | parallel `kubeadm init` races the etcd cluster |
| Worker plays use `serial: 33%` | a bad change never takes the whole pool down |
| Secrets use `no_log: true` | otherwise they land in the job output |
| Kubernetes packages are held | an unattended minor bump breaks the cluster |
