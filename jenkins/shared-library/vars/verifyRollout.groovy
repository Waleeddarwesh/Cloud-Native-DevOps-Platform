/**
 * verifyRollout — read-only confirmation that ArgoCD actually shipped what the
 * pipeline promoted.
 *
 * Bound to a kubeconfig for the `ci-verifier` service account, which holds
 * get/list/watch and nothing more. The pipeline can observe a rollout; it
 * cannot cause one. If this step could `apply`, "git is the only source of
 * truth" would be a convention rather than a constraint.
 */
def call(Map config = [:]) {
    def namespace      = config.namespace ?: 'ivolve'
    def deployment     = config.deployment ?: error('deployment is required')
    def expectedImage  = config.expectedImage
    def timeoutMinutes = config.timeoutMinutes ?: 10
    def credentialsId  = config.credentialsId ?: 'kubeconfig'

    withCredentials([file(credentialsId: credentialsId, variable: 'KUBECONFIG')]) {

        // Wait for ArgoCD to observe the commit and start the rollout before
        // asking about its status. Without this the check races the sync and
        // reports success against the previous ReplicaSet.
        if (expectedImage) {
            timeout(time: timeoutMinutes, unit: 'MINUTES') {
                waitUntil(initialRecurrencePeriod: 15000) {
                    def current = sh(
                        returnStdout: true,
                        script: """
                            kubectl -n ${namespace} get deploy ${deployment} \\
                                -o jsonpath='{.spec.template.spec.containers[0].image}'
                        """
                    ).trim()

                    echo "running: ${current}   expected: ${expectedImage}"
                    return current == expectedImage
                }
            }
        }

        sh """
            kubectl -n ${namespace} rollout status deploy/${deployment} \\
                --timeout=${timeoutMinutes}m
        """

        // Print the end state either way — this is what someone reads first
        // when a deploy has gone wrong.
        sh """
            echo '--- pods ---'
            kubectl -n ${namespace} get pods -l app.kubernetes.io/name=${deployment} -o wide
            echo '--- recent events ---'
            kubectl -n ${namespace} get events --sort-by=.lastTimestamp | tail -20
        """
    }
}
