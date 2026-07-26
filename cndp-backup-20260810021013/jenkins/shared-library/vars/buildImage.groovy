/**
 * buildImage — build a container image with BuildKit.
 *
 *   buildImage(
 *     workingDir: 'application/ivolve-api',
 *     imageName:  "${REGISTRY}/ivolve-api",
 *     imageTag:   env.IMAGE_TAG,
 *     buildArgs:  ['APP_VERSION': '1.2.3']
 *   )
 */
def call(Map config = [:]) {
    def workingDir = config.workingDir ?: '.'
    def imageName  = config.imageName ?: error('imageName is required')
    def imageTag   = config.imageTag ?: env.BUILD_NUMBER
    def dockerfile = config.dockerfile ?: 'Dockerfile'
    def buildArgs  = config.buildArgs ?: [:]
    def target     = config.target

    def argString = buildArgs.collect { k, v -> "--build-arg ${k}=${v}" }.join(' ')
    def targetArg = target ? "--target ${target}" : ''

    dir(workingDir) {
        echo "Building ${imageName}:${imageTag}"

        // Cache from the previous image so an unchanged dependency layer is
        // not rebuilt on every commit. Failure to pull is not fatal — the
        // first build of a new service has nothing to cache from.
        sh """
            docker pull ${imageName}:cache || true

            DOCKER_BUILDKIT=1 docker build \
                --file ${dockerfile} \
                --tag ${imageName}:${imageTag} \
                --cache-from ${imageName}:cache \
                --build-arg BUILDKIT_INLINE_CACHE=1 \
                --label org.opencontainers.image.revision=${env.GIT_COMMIT ?: 'unknown'} \
                --label org.opencontainers.image.version=${imageTag} \
                --label org.opencontainers.image.created=\$(date -u +%Y-%m-%dT%H:%M:%SZ) \
                --label org.opencontainers.image.source=${env.GIT_URL ?: ''} \
                ${argString} ${targetArg} \
                .
        """

        // A tag that moves is a tag you cannot roll back to. `latest` exists
        // only as a convenience pointer; deployments always use the immutable
        // build tag.
        sh "docker tag ${imageName}:${imageTag} ${imageName}:cache"
    }

    return "${imageName}:${imageTag}"
}
