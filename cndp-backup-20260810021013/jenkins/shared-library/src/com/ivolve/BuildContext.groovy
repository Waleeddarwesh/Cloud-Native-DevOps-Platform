package com.ivolve

/**
 * Build metadata resolved once and passed around, rather than each step
 * re-deriving it from the environment and disagreeing about the answer.
 */
class BuildContext implements Serializable {

    private static final long serialVersionUID = 1L

    String serviceName
    String gitCommit
    String gitBranch
    String buildNumber
    String environment
    String registry

    /**
     * The image tag. Build number plus short commit: monotonic enough to sort,
     * and traceable back to exactly one source revision. Never 'latest' —
     * a tag that moves is a tag you cannot roll back to.
     */
    String imageTag() {
        return "${buildNumber}-${gitCommit?.take(7)}"
    }

    String imageRef() {
        return "${registry}/${serviceName}:${imageTag()}"
    }

    /** Production deploys only from main; anything else is a mistake caught early. */
    boolean isReleasable() {
        return gitBranch in ['main', 'master'] || gitBranch?.startsWith('release/')
    }

    String targetNamespace() {
        return environment == 'dev' ? 'ivolve-dev' : 'ivolve'
    }

    @Override
    String toString() {
        return "BuildContext(service=${serviceName}, tag=${imageTag()}, env=${environment})"
    }
}
