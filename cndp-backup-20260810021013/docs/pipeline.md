# CI/CD pipeline

Full stage diagram: [diagrams/cicd-pipeline.txt](../diagrams/cicd-pipeline.txt).

## Trigger

A GitHub webhook on push. Jenkins polling is the fallback, and it is a poor one
— polling adds minutes of latency to the feedback developers actually feel.

```
Payload URL   https://jenkins.<domain>/github-webhook/
Content type  application/json
Secret        stored at ivolve-<env>/ci/github
Events        push
```

## Stages

| # | Stage | Fails on | What it protects |
|---|-------|----------|------------------|
| 1 | Checkout | — | resolves the commit → the immutable build tag |
| 2 | Build & Test | any failing test | nothing is built |
| 3a | SonarQube | — (submits only) | — |
| 3b | Trivy fs + config | HIGH/CRITICAL dependency CVE | nothing is built |
| 4 | Quality gate | coverage, rating, hotspots | nothing is built |
| 5 | Build image | build failure | — |
| 6 | Trivy image | HIGH/CRITICAL in layers | **nothing is published** |
| 7 | Push | registry rejection | — |
| 8 | GitOps commit | branch protection, conflict | nothing is deployed |
| 9 | Verify rollout | rollout timeout | previous version keeps serving |

Stages 3a and 3b run in parallel. They are independent, and running them
sequentially adds minutes to every build for no benefit.

## Why the image scan runs before the push

Scanning after the push means a vulnerable image sits in the registry, taggable
and pullable, waiting for someone to deploy it by accident. Scanning before
means it never exists outside the agent.

`--ignore-unfixed` is set. Blocking on a vulnerability with no available patch
does not make anything safer; it teaches people to bypass the gate. Accepted
findings go in `.trivyignore` with an owner and a review date.

## The quality gate

`waitForQualityGate abortPipeline: true` is what makes SonarQube more than a
dashboard. Without it the analysis is advisory and, within a sprint, ignored.

The gate applies to **new code only**:

| Condition | Threshold |
|-----------|-----------|
| Coverage on new code | ≥ 80% |
| Duplicated lines on new code | ≤ 3% |
| Security rating on new code | A |
| Reliability rating on new code | A |
| Security hotspots reviewed | 100% |

Scoping to new code is what makes the gate enforceable. A gate on total
coverage in a legacy codebase either blocks every change or is set so low it
means nothing.

## Image tagging

```
<build-number>-<short-sha>     e.g. 412-a3f9c21
```

Monotonic enough to sort, traceable to exactly one revision. **Never `latest`**
— a tag that moves is a tag you cannot roll back to. ECR repositories are
configured `IMMUTABLE`, so the digest behind a tag cannot change after the
pipeline recorded it.

## Shared library

Pipeline logic lives in `jenkins/shared-library/vars/`. Before it existed,
every service's Jenkinsfile carried its own copy of the docker login, the Trivy
invocation, the sed that rewrote a manifest — and fixing a credential leak in
one of them fixed it in exactly one of them.

Now a security fix to `pushImage.groovy` applies to every pipeline on the next
build, and a new service gets a correct pipeline in twenty lines.

Conventions:

- Every step takes a named `Map`. Positional arguments break the moment a
  parameter is added.
- Required parameters call `error()` immediately — failing at the top of a step
  is far cheaper to diagnose than a null halfway through a shell command.
- Credentials are bound with `withCredentials` and released in a `finally`.
  `pushImage` logs out unconditionally so a shared agent never leaves a valid
  docker credential for the next job.
- Nothing interpolates a secret into a logged command. Token-bearing URLs are
  built inside `set +x` blocks.

## Agents

The controller runs `numExecutors: 0` and `mode: EXCLUSIVE` — it schedules,
it never builds. Builds run on a container agent with every tool pinned:
Maven, kubectl, Helm, Kustomize, Trivy, SonarScanner.

Docker-outside-of-Docker: the agent uses the host daemon through a mounted
socket rather than a nested privileged daemon. Faster, and it avoids
`--privileged` entirely. The trade-off is that agents share the host daemon and
must therefore be trusted.

The Trivy vulnerability database is baked into the agent image, so the first
build of the day does not pay a multi-minute download inside the pipeline.

## Where the pipeline ends

Stage 8 commits the new tag and pushes. **That is the end of CI.** ArgoCD
deploys. See [gitops-workflow.md](gitops-workflow.md) for why.

Stage 9 verifies, using a kubeconfig bound to the `ci-verifier` service account
— get, list and watch, nothing more. The pipeline can observe a rollout; it
cannot cause one.

## Adding a service

1. Add the source under `application/<service>/` with a multi-stage,
   non-root Dockerfile.
2. Copy `jenkins/pipelines/Jenkinsfile` and change `SERVICE_NAME`, `APP_DIR`
   and `SONAR_PROJECT`.
3. Add base manifests under `kubernetes/base/`.
4. Add the image to `kubernetes/overlays/*/kustomization.yaml`.
5. Add the ECR repository to `ecr_repositories` in the environment tfvars.

## Local reproduction

```bash
./scripts/validate-all.sh      # every check CI runs

cd application/ivolve-api
mvn -B clean verify
docker build -t ivolve-api:local .
trivy image --severity HIGH,CRITICAL ivolve-api:local
```
