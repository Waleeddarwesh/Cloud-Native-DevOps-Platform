# Runbooks

Every alert in `monitoring/prometheus/rules/` links here. Each entry follows the
same shape: what fired, what it means, how to confirm, how to fix.

---

## Service down

**Alert** `IvolveServiceDown` · severity critical

Every replica of a service is unreachable to Prometheus. Users are almost
certainly seeing errors.

```bash
kubectl -n ivolve get pods -l app.kubernetes.io/name=ivolve-api
kubectl -n ivolve describe deploy ivolve-api
kubectl -n ivolve get events --sort-by=.lastTimestamp | tail -30
```

**Check the last deploy first.** Most outages are the most recent change:

```bash
git log --oneline -5 kubernetes/overlays/prod/
argocd app history ivolve-prod
```

If a recent deploy is the cause:

```bash
git revert <sha> && git push          # ArgoCD reconciles in ~3 minutes
argocd app rollback ivolve-prod <id>  # faster, but fix git immediately after —
                                      # selfHeal will otherwise undo your rollback
```

If not a deploy: check whether the nodes are healthy (`kubectl get nodes`) and
whether the database is reachable — a failed `readyz` drains every pod at once,
which looks identical to the service being down.

---

## High error rate

**Alert** `IvolveHighErrorRate` · severity critical

5xx ratio above 5% for five minutes.

```bash
# Which service, and is it all of them or one?
kubectl -n ivolve logs -l app.kubernetes.io/name=ivolve-api --tail=200 | grep -i error

# Is it the database?
kubectl -n ivolve exec deploy/ivolve-api -- \
  wget -qO- localhost:8080/actuator/health/readiness
```

Order of suspicion: recent deploy → database → downstream dependency → resource
exhaustion. Check the Grafana deploy annotations on the overview dashboard;
they mark exactly when each rollout landed.

---

## CrashLoopBackOff

**Alert** `PodCrashLooping` · severity critical

```bash
# --previous is the important flag: the current container has not logged yet
kubectl -n ivolve logs <pod> --previous
kubectl -n ivolve describe pod <pod>
```

| Symptom in describe | Cause | Fix |
|---------------------|-------|-----|
| `ImagePullBackOff` | tag does not exist, or no pull credential | check the tag in the overlay; check the ECR policy |
| `CreateContainerConfigError` | referenced Secret or ConfigMap missing | `kubectl get secret ivolve-db` — often External Secrets has not synced |
| `OOMKilled` | memory limit too low | raise the limit; check for a leak first |
| Liveness probe failing | app slow to start | that is what `startupProbe` is for — raise `failureThreshold` |
| Exit code 1 immediately | config error | read the previous logs; usually a missing env var |

---

## Node NotReady

**Alert** `KubeNodeNotReady` · severity critical

Pods on this node will be evicted after the toleration period (default 5
minutes).

```bash
kubectl describe node <node>          # look at Conditions
ssh -J ubuntu@<bastion> ubuntu@<node>

sudo systemctl status kubelet
sudo journalctl -u kubelet -n 100 --no-pager
sudo systemctl status containerd
df -h                                  # DiskPressure is the usual cause
```

Common causes and fixes:

- **Disk full** — usually accumulated images. `sudo crictl rmi --prune`
- **kubelet crashed** — `sudo systemctl restart kubelet`
- **containerd wedged** — `sudo systemctl restart containerd`, then kubelet
- **Certificate expired** — `sudo kubeadm certs check-expiration`

If the node does not recover, let the ASG replace it:

```bash
kubectl drain <node> --ignore-daemonsets --delete-emptydir-data
aws autoscaling terminate-instance-in-auto-scaling-group \
  --instance-id <id> --should-decrement-desired-capacity=false
kubectl delete node <node>
```

---

## etcd quorum

**Alert** `EtcdInsufficientMembers` · severity critical

**This is the most serious alert in the platform.** With quorum lost, the API
server is read-only and no change can be applied.

```bash
ssh -J ubuntu@<bastion> ubuntu@<control-plane-1>

sudo ETCDCTL_API=3 etcdctl \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  member list -w table
```

**Do not restart the surviving members.** With 3 members and 1 down you still
have quorum; restarting another loses it.

Remove the dead member and add a replacement:

```bash
sudo etcdctl member remove <failed-member-id>

# On the replacement node:
sudo kubeadm join <endpoint>:6443 \
  --token <token> --discovery-token-ca-cert-hash <hash> \
  --control-plane --certificate-key <key>
```

If quorum is already lost, restore from a snapshot — see below.

---

## etcd restore

Last resort. This rebuilds cluster state from a snapshot; anything created
after the snapshot is gone.

```bash
# 1. Stop the API server on every control plane node
sudo mv /etc/kubernetes/manifests/kube-apiserver.yaml /tmp/

# 2. Fetch the snapshot
aws s3 cp s3://ivolve-prod-backup/etcd/etcd-snapshot-<stamp>.db /tmp/

# 3. Verify it BEFORE destroying the current data directory
sudo ETCDCTL_API=3 etcdctl --write-out=table snapshot status /tmp/etcd-snapshot-<stamp>.db

# 4. Restore
sudo mv /var/lib/etcd /var/lib/etcd.broken
sudo ETCDCTL_API=3 etcdctl snapshot restore /tmp/etcd-snapshot-<stamp>.db \
  --data-dir=/var/lib/etcd \
  --initial-cluster=<name>=https://<ip>:2380 \
  --initial-advertise-peer-urls=https://<ip>:2380

sudo chown -R etcd:etcd /var/lib/etcd

# 5. Bring the API server back
sudo mv /tmp/kube-apiserver.yaml /etc/kubernetes/manifests/

# 6. Verify
kubectl get nodes
kubectl -n argocd get applications     # ArgoCD reconciles workloads back from git
```

Step 6 is where GitOps pays for itself: workload state comes back from git
automatically. Only cluster-level objects not in git need attention.

---

## ArgoCD out of sync

**Alert** `ArgoCDApplicationOutOfSync` · severity warning

With `selfHeal` enabled, a sustained OutOfSync means the sync is *erroring*,
not merely pending.

```bash
argocd app get ivolve-prod
argocd app diff ivolve-prod
kubectl -n argocd logs deploy/argocd-application-controller --tail=100
```

| Cause | Fix |
|-------|-----|
| Invalid manifest | `kustomize build kubernetes/overlays/prod` locally |
| Missing CRD | the wave-0 Application has not synced; sync it first |
| Repo unreachable | check the `ivolve-gitops-repo` Secret and token expiry |
| Permission denied | the resource kind is outside the AppProject whitelist |

```bash
argocd app sync ivolve-prod --prune
```

---

## Rollout stuck

Deployment shows fewer available than desired for more than 15 minutes.

```bash
kubectl -n ivolve rollout status deploy/ivolve-api
kubectl -n ivolve describe deploy ivolve-api
kubectl -n ivolve get rs -l app.kubernetes.io/name=ivolve-api
```

With `maxUnavailable: 0`, a failing readiness probe stalls the rollout **with
the old version still serving every request**. That is working as designed — no
user is affected while you diagnose.

```bash
kubectl -n ivolve logs -l app.kubernetes.io/name=ivolve-api --tail=100
kubectl -n ivolve rollout undo deploy/ivolve-api   # then fix git
```

If pods are Pending rather than failing, it is scheduling: check node capacity,
`topologySpreadConstraints`, and the namespace ResourceQuota.

---

## PVC filling up

**Alert** `PersistentVolumeFillingUp` · severity warning

The gp3 StorageClass has `allowVolumeExpansion: true`, so the volume can grow
in place:

```bash
kubectl -n ivolve patch pvc ivolve-logs -p \
  '{"spec":{"resources":{"requests":{"storage":"20Gi"}}}}'
kubectl -n ivolve get pvc ivolve-logs -w
```

The filesystem resize happens online. Shrinking is not possible — size up
conservatively.

---

## Certificate not renewing

**Alert** `CertificateExpiringSoon` · severity warning

cert-manager renews at 30 days remaining. Reaching 14 means renewal is failing.

```bash
kubectl -n ivolve describe certificate ivolve-tls
kubectl -n ivolve get certificaterequest,order,challenge
kubectl -n cert-manager logs deploy/cert-manager --tail=100
```

Almost always the HTTP-01 challenge: the ACME server cannot reach
`/.well-known/acme-challenge/` through the ALB and ingress. Confirm DNS
resolves to the ALB and that the ingress class matches.

Let's Encrypt rate limits are 5 failures per account per hour — do not loop on
retries while debugging.

---

## Jenkins queue backlog

**Alert** `JenkinsBuildQueueBacklog` · severity warning

```bash
ssh -J ubuntu@<bastion> ubuntu@<cicd-host>
docker ps | grep jenkins-agent
docker logs jenkins-agent --tail=50
```

The controller runs zero executors by design (`numExecutors: 0`), so every
build needs an agent. If the agent is offline, everything queues.

```bash
docker restart jenkins-agent
# or re-provision:
ansible-playbook playbooks/30-cicd-stack.yml --tags agents
```

---

## Database failover

RDS Multi-AZ fails over automatically in roughly 60 seconds. Applications see
connection errors during the switch; the connection pool recovers on its own.

```bash
aws rds describe-events --source-identifier ivolve-prod-mysql \
  --source-type db-instance --duration 60

# Confirm the endpoint now points at the new primary
kubectl -n ivolve exec deploy/ivolve-api -- \
  wget -qO- localhost:8080/actuator/health/readiness
```

No action is usually required. If pods do not recover, restart them to force a
fresh DNS resolution:

```bash
kubectl -n ivolve rollout restart deploy/ivolve-api
```

---

## Full platform verification

After any incident:

```bash
./scripts/health-check.sh prod
```

Non-zero exit names what is still wrong.
