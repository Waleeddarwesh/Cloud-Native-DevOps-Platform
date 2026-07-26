# syntax=docker/dockerfile:1.7
#
# Jenkins build agent. Every tool a pipeline needs is baked in and pinned, so a
# build never depends on what happens to be installed on the host — and a build
# from six months ago still reproduces.
FROM jenkins/inbound-agent:3256.v88a_f6e922152-1-jdk17

USER root

ARG MAVEN_VERSION=3.9.8
ARG TRIVY_VERSION=0.54.1
ARG KUBECTL_VERSION=1.30.4
ARG HELM_VERSION=3.15.3
ARG KUSTOMIZE_VERSION=5.4.2
ARG SONAR_SCANNER_VERSION=6.1.0.4477

RUN apt-get update && apt-get install -y --no-install-recommends \
        curl git jq unzip ca-certificates gnupg lsb-release \
        python3 python3-pip \
    && rm -rf /var/lib/apt/lists/*

# --- Docker CLI only. The agent talks to the host daemon over a mounted
# socket rather than running a nested privileged daemon of its own.
RUN install -m 0755 -d /etc/apt/keyrings \
    && curl -fsSL https://download.docker.com/linux/debian/gpg \
        | gpg --dearmor -o /etc/apt/keyrings/docker.gpg \
    && echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/debian $(lsb_release -cs) stable" \
        > /etc/apt/sources.list.d/docker.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends docker-ce-cli docker-buildx-plugin \
    && rm -rf /var/lib/apt/lists/*

# --- Maven
RUN curl -fsSL "https://archive.apache.org/dist/maven/maven-3/${MAVEN_VERSION}/binaries/apache-maven-${MAVEN_VERSION}-bin.tar.gz" \
      | tar -xz -C /opt \
    && ln -s "/opt/apache-maven-${MAVEN_VERSION}/bin/mvn" /usr/local/bin/mvn

# --- kubectl
RUN curl -fsSLo /usr/local/bin/kubectl \
      "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl" \
    && chmod +x /usr/local/bin/kubectl

# --- Helm
RUN curl -fsSL "https://get.helm.sh/helm-v${HELM_VERSION}-linux-amd64.tar.gz" \
      | tar -xz -C /tmp \
    && mv /tmp/linux-amd64/helm /usr/local/bin/helm \
    && rm -rf /tmp/linux-amd64

# --- Kustomize: the GitOps step edits image tags structurally rather than
# with sed, so this is a hard dependency of updateGitOpsRepo.
RUN curl -fsSL "https://github.com/kubernetes-sigs/kustomize/releases/download/kustomize%2Fv${KUSTOMIZE_VERSION}/kustomize_v${KUSTOMIZE_VERSION}_linux_amd64.tar.gz" \
      | tar -xz -C /usr/local/bin

# --- Trivy
RUN curl -fsSL "https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz" \
      | tar -xz -C /tmp \
    && mv /tmp/trivy /usr/local/bin/trivy \
    && chmod +x /usr/local/bin/trivy

# --- SonarScanner (for the non-Maven services)
RUN curl -fsSLo /tmp/sonar-scanner.zip \
      "https://binaries.sonarsource.com/Distribution/sonar-scanner-cli/sonar-scanner-cli-${SONAR_SCANNER_VERSION}-linux-x64.zip" \
    && unzip -q /tmp/sonar-scanner.zip -d /opt \
    && ln -s "/opt/sonar-scanner-${SONAR_SCANNER_VERSION}-linux-x64/bin/sonar-scanner" /usr/local/bin/sonar-scanner \
    && rm /tmp/sonar-scanner.zip

# The agent must be able to reach the mounted docker socket. Matching the
# host's docker gid is what makes that work without granting root.
ARG DOCKER_GID=999
RUN groupadd -f -g ${DOCKER_GID} docker && usermod -aG docker jenkins

# Warm the vulnerability database into the image so the first build of the day
# does not pay a multi-minute download inside the pipeline.
RUN mkdir -p /home/jenkins/.cache/trivy \
    && trivy image --download-db-only --cache-dir /home/jenkins/.cache/trivy \
    && chown -R jenkins:jenkins /home/jenkins/.cache

USER jenkins
WORKDIR /home/jenkins/agent

ENV TRIVY_CACHE_DIR=/home/jenkins/.cache/trivy \
    MAVEN_OPTS="-Dmaven.repo.local=/home/jenkins/agent/.m2/repository"
