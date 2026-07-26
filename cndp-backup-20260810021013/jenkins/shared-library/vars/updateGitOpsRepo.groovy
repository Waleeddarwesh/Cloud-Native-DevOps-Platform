/**
 * updateGitOpsRepo — the hand-off from CI to CD.
 *
 * The pipeline does not deploy. It commits the new image tag to the GitOps
 * repository and stops. ArgoCD notices the commit and reconciles the cluster.
 *
 * Two consequences worth being explicit about:
 *   1. Every change to what is running has a commit, an author and a diff.
 *   2. Jenkins needs no write access to the cluster at all — its blast radius
 *      is a git branch, not a production namespace.
 *
 *   updateGitOpsRepo(
 *     repoUrl:       'https://github.com/org/platform.git',
 *     environment:   'prod',
 *     serviceName:   'ivolve-api',
 *     imageName:     "${REGISTRY}/ivolve-api",
 *     imageTag:      env.IMAGE_TAG,
 *     credentialsId: 'github-credentials'
 *   )
 */
def call(Map config = [:]) {
    def repoUrl       = config.repoUrl ?: error('repoUrl is required')
    def environment   = config.environment ?: 'dev'
    def serviceName   = config.serviceName ?: error('serviceName is required')
    def imageName     = config.imageName ?: error('imageName is required')
    def imageTag      = config.imageTag ?: env.BUILD_NUMBER
    def credentialsId = config.credentialsId ?: 'github-credentials'
    def branch        = config.branch ?: 'main'
    def gitEmail      = config.gitEmail ?: 'ci@ivolve.example.com'
    def gitUser       = config.gitUser ?: 'ivolve-ci'

    def workDir = "gitops-${env.BUILD_NUMBER}"

    withCredentials([usernamePassword(
        credentialsId: credentialsId,
        usernameVariable: 'GIT_USER',
        passwordVariable: 'GIT_TOKEN'
    )]) {
        // The clone URL carries the token, so it must never be echoed. `set +x`
        // around every command that interpolates it keeps it out of the log.
        sh """
            set +x
            rm -rf ${workDir}
            AUTH_URL=\$(echo "${repoUrl}" | sed "s#https://#https://\${GIT_USER}:\${GIT_TOKEN}@#")
            git clone --depth 1 --branch ${branch} "\$AUTH_URL" ${workDir} 2>/dev/null
            set -x
        """

        dir(workDir) {
            def overlayFile = "kubernetes/overlays/${environment}/kustomization.yaml"

            // Kustomize owns the image tag, so the edit is a structured
            // operation rather than a `sed` against a Deployment manifest.
            // `kustomize edit` fails loudly if the target does not exist;
            // a blind sed would silently succeed and change nothing.
            sh """
                test -f ${overlayFile} || { echo "missing overlay: ${overlayFile}"; exit 1; }
                cd kubernetes/overlays/${environment}
                kustomize edit set image ${serviceName}=${imageName}:${imageTag}
            """

            def changed = sh(
                script: 'git status --porcelain',
                returnStdout: true
            ).trim()

            if (!changed) {
                // A rebuild of an identical commit produces the same tag.
                // That is not an error; it is the pipeline being idempotent.
                echo "No manifest change for ${serviceName}:${imageTag} — already current."
                return
            }

            sh """
                set +x
                git config user.email "${gitEmail}"
                git config user.name  "${gitUser}"

                git add ${overlayFile}
                git commit -m "deploy(${environment}): ${serviceName} ${imageTag}

Image:  ${imageName}:${imageTag}
Commit: ${env.GIT_COMMIT ?: 'unknown'}
Build:  ${env.BUILD_URL ?: 'n/a'}

[skip ci]"

                AUTH_URL=\$(echo "${repoUrl}" | sed "s#https://#https://\${GIT_USER}:\${GIT_TOKEN}@#")

                # Rebase before pushing: two services promoting at once would
                # otherwise race and one push would be rejected.
                git pull --rebase "\$AUTH_URL" ${branch}
                git push "\$AUTH_URL" HEAD:${branch}
                set -x
            """

            echo "GitOps commit pushed. ArgoCD will reconcile ${environment} to ${imageTag}."
        }
    }

    // Leave no clone containing an authenticated remote on a shared agent.
    sh "rm -rf ${workDir}"
}
