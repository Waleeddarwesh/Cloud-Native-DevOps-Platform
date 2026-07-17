# ivolve-pipeline-library

Shared pipeline steps. Loaded implicitly by the controller (configured in
JCasC), so a Jenkinsfile only needs:

```groovy
@Library('ivolve-pipeline-library@main') _
```

## Why a shared library

Before: every service's Jenkinsfile carried its own copy of the docker login,
the trivy invocation, the sed that rewrote a manifest. Fixing the credential
leak in one of them fixed it in exactly one of them.

After: the logic lives here once. A security fix to `pushImage.groovy` applies
to every pipeline on the next build, and a new service gets a correct pipeline
in twenty lines.

## Steps

| Step | Purpose |
|------|---------|
| `buildApp` | compile, test, package — Maven, Gradle or npm |
| `buildImage` | BuildKit image build with layer caching and OCI labels |
| `pushImage` | authenticated push + CycloneDX SBOM |
| `trivyScan` | fs / image / IaC scanning with an explicit blocking policy |
| `runSonarScan` | submit analysis, scoped to new code on branches and PRs |
| `updateGitOpsRepo` | the CI→CD hand-off: commit the new tag, let ArgoCD deploy |
| `verifyRollout` | read-only confirmation the rollout landed |
| `notify` | one definition of what a build outcome looks like |

## Layout

```
shared-library/
├── vars/                # global steps, callable by name from any Jenkinsfile
├── src/com/ivolve/      # classes for logic too complex for a var
└── resources/           # templates and static files loaded with libraryResource
```

## Conventions

- **Every step takes a named `Map`.** Positional arguments break the moment a
  parameter is added; named ones stay backward-compatible.
- **Required parameters call `error()` immediately.** Failing at the top of a
  step is far cheaper to diagnose than a null halfway through a shell command.
- **Credentials are bound with `withCredentials` and released.** `pushImage`
  logs out in a `finally` so a shared agent never leaves a usable docker
  credential behind for the next job.
- **Nothing interpolates a secret into a logged command.** Token-bearing URLs
  are built inside `set +x` blocks.

## Testing a change

```bash
# Point a branch of the library at a test job before merging:
@Library('ivolve-pipeline-library@my-branch') _
```

Library changes are not covered by the application quality gate, so they get
reviewed on the same standard as production code — a broken step breaks every
pipeline at once.
