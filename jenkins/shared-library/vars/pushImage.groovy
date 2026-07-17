/**
 * pushImage — authenticate, push the immutable tag, optionally publish an SBOM.
 *
 * The credentials are bound only for the duration of the push and the
 * registry logout is unconditional, so a shared agent never leaves a valid
 * docker credential on disk for the next job to find.
 */
def call(Map config = [:]) {
    def imageName     = config.imageName ?: error('imageName is required')
    def imageTag      = config.imageTag ?: env.BUILD_NUMBER
    def credentialsId = config.credentialsId ?: 'registry-credentials'
    def generateSbom  = config.get('generateSbom', true)
    def registry      = imageName.tokenize('/')[0]

    try {
        withCredentials([usernamePassword(
            credentialsId: credentialsId,
            usernameVariable: 'REGISTRY_USER',
            passwordVariable: 'REGISTRY_PASS'
        )]) {
            // --password-stdin, never `-p` on the command line: the latter
            // leaks the password into the process list and the build log.
            sh """
                echo "\$REGISTRY_PASS" | docker login ${registry} -u "\$REGISTRY_USER" --password-stdin
                docker push ${imageName}:${imageTag}
            """
        }

        if (generateSbom) {
            sh """
                trivy image --format cyclonedx \
                    --output sbom-${imageTag}.json \
                    ${imageName}:${imageTag}
            """
            archiveArtifacts artifacts: "sbom-${imageTag}.json", allowEmptyArchive: true
        }

        echo "Pushed ${imageName}:${imageTag}"

    } finally {
        sh "docker logout ${registry} || true"
    }
}
