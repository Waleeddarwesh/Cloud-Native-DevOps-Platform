# Security policy

## Reporting a vulnerability

**Do not open a public issue.**

Email `waleeddarwesh365@gmail.com` with:

- what the vulnerability is and where
- steps to reproduce
- the impact you believe it has

Expect an acknowledgement within 48 hours and an assessment within a week.

## Scope

In scope: the Terraform modules, Ansible roles, Kubernetes manifests, Helm
chart, Jenkins shared library and the two application services in this
repository.

Out of scope: vulnerabilities in upstream dependencies that already have a
public advisory — those are handled by the Trivy gate in the pipeline. Report
those upstream.

## What this repository does about security

See [docs/security.md](docs/security.md) for the full posture: pipeline gates,
container hardening, network policy, RBAC, audit policy and the threat model.

If you find a committed credential, treat it as compromised and say so
immediately. Rotation comes first; cleaning history second. Rewriting history
does not un-compromise a key that was pushed.
