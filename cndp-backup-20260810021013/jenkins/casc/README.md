# Jenkins Configuration as Code

The controller's configuration lives in
[`infrastructure/ansible/roles/jenkins-controller/templates/jenkins.yaml.j2`](../../infrastructure/ansible/roles/jenkins-controller/templates/jenkins.yaml.j2),
rendered by Ansible so that environment values (domain, SonarQube host, library
repository) come from `group_vars` rather than being duplicated per environment.

It is referenced here rather than copied. Two copies of a JCasC file diverge,
and the one that is actually loaded is whichever `CASC_JENKINS_CONFIG` points
at — which is not always the one someone edited.

## What is declared

| Section | Contents |
|---------|----------|
| `jenkins` | `numExecutors: 0`, `mode: EXCLUSIVE`, security realm, role-based authorization, the permanent agent node |
| `unclassified` | the shared library (git-backed), SonarQube server, build discarders |
| `tool` | pinned Maven, JDK and Git installations |
| `credentials` | git, registry, SonarQube token, kubeconfig — all from `${ENV_VAR}` |
| `jobs` | the multibranch pipeline, defined in Job DSL |

## Why credentials are `${...}` placeholders

JCasC resolves `${JENKINS_ADMIN_PASSWORD}` and friends from the process
environment. Those variables are injected by a systemd drop-in rendered from
Ansible Vault at service start, so no credential value is ever written to the
Jenkins home directory or committed to this repository.

Rotating one is therefore: update Secrets Manager, re-run the role, restart the
service. See `scripts/rotate-secrets.sh`.

## Plugins

Pinned in
[`plugins.txt.j2`](../../infrastructure/ansible/roles/jenkins-controller/templates/plugins.txt.j2)
and installed with `--latest false`. An unpinned plugin set means the controller
you rebuild in six months is not the controller running today.
