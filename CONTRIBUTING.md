# Contributing

## Before you push

```bash
./scripts/validate-all.sh
```

Runs everything CI runs: `terraform fmt` and `validate`, `tflint`,
`ansible-lint`, `yamllint`, `kustomize build` on all three overlays,
`helm lint`, `shellcheck`, and a `gitleaks` secret scan.

Catching a formatting error locally costs seconds. Catching it in the pipeline
costs a round trip and a red build in front of the team.

## Branches and commits

```
main            protected — no direct pushes, review required
feature/<name>  new work
fix/<name>      bug fixes
```

[Conventional Commits](https://www.conventionalcommits.org/):

```
feat(k8s): add PodDisruptionBudget to the storefront deployment
fix(terraform): correct the database subnet CIDR calculation
docs(adr): record why CPU limits are omitted
chore(deps): bump Calico to v3.28.0
```

Deploy commits from the pipeline carry `[skip ci]`. Without it the GitOps
commit triggers a build, which produces another GitOps commit, and so on.

## Pull requests

Explain **why**, not what — the diff already says what. A PR that changes a
threshold, a limit or a policy should say what it is trading off.

A PR is ready when:

- [ ] `./scripts/validate-all.sh` passes
- [ ] no secret, key or token is in the diff
- [ ] a non-obvious decision is recorded in `docs/adr/`
- [ ] a new alert has a runbook entry
- [ ] a new manifest sets resource requests, probes and a security context

## Standards

**Terraform** — modules take `name_prefix` and `tags`; no hardcoded regions or
account IDs; every variable has a `description`; secrets are never inputs.

**Ansible** — every role is idempotent, and a second run must be a no-op or you
cannot trust it. Package versions come from `group_vars/all.yml`. Tasks
handling credentials set `no_log: true`.

**Kubernetes** — every container declares requests, probes and a security
context. Every Deployment has a PDB and a matching HPA where it makes sense.
Labels follow `app.kubernetes.io/*`.

**Groovy** — steps take a named `Map`; required parameters `error()` at the
top; credentials are released in a `finally`.

**Shell** — `set -euo pipefail`, `shellcheck`-clean, quoted variables.

## Adding an alert

An alert without a runbook is noise. Add both:

1. The rule in `monitoring/prometheus/rules/platform-alerts.yaml`, with a
   `runbook_url` annotation.
2. The matching section in `docs/runbooks.md`: what fired, what it means, how
   to confirm, how to fix.

Ask whether the on-call engineer can actually *do* something at 3am. If not, it
is a dashboard panel, not an alert.

## Secrets

Never commit a credential. `.gitignore` blocks the obvious patterns and
`gitleaks` runs in `validate-all.sh`, but neither is a substitute for care.

If one does get committed: **rotate it first**, then clean the history. A
credential in a public repository's history is compromised the moment it is
pushed, and rewriting history does not un-compromise it.

## Reporting a vulnerability

Do not open a public issue. See [docs/security.md](docs/security.md).
