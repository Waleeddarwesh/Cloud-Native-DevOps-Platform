/**
 * trivyScan — filesystem, image or IaC scanning, with an explicit policy on
 * what blocks the build.
 *
 * Failing on HIGH/CRITICAL is the point: a scan that only warns becomes noise
 * within a sprint and stops being read. `ignoreUnfixed` keeps that policy
 * honest — blocking on a vulnerability with no available patch only teaches
 * people to bypass the gate.
 *
 *   trivyScan(target: 'app/', scanType: 'fs', severity: 'HIGH,CRITICAL')
 */
def call(Map config = [:]) {
    def target        = config.target ?: '.'
    def scanType      = config.scanType ?: 'fs'          // fs | image | config | repo
    def severity      = config.severity ?: 'HIGH,CRITICAL'
    def failOnFound   = config.get('failOnFound', true)
    def ignoreUnfixed = config.get('ignoreUnfixed', false)
    def reportName    = config.reportName ?: "trivy-${scanType}"

    def exitCode    = failOnFound ? 1 : 0
    def unfixedFlag = ignoreUnfixed ? '--ignore-unfixed' : ''

    echo "Trivy ${scanType} scan of ${target} (severity ${severity}, blocking: ${failOnFound})"

    // Table output to the console first, so a failure is diagnosable straight
    // from the build log without downloading an artifact.
    sh """
        trivy ${scanType} \\
            --severity ${severity} \\
            --format table \\
            --no-progress \\
            ${unfixedFlag} \\
            ${target} || true
    """

    sh """
        trivy ${scanType} \\
            --severity ${severity} \\
            --format json \\
            --output ${reportName}.json \\
            --no-progress \\
            ${unfixedFlag} \\
            ${target} || true
    """

    // The gating run: --exit-code 1 turns a finding into a build failure.
    def status = sh(
        returnStatus: true,
        script: """
            trivy ${scanType} \\
                --severity ${severity} \\
                --exit-code ${exitCode} \\
                --no-progress \\
                --quiet \\
                ${unfixedFlag} \\
                ${target}
        """
    )

    if (status != 0) {
        def found = sh(
            returnStdout: true,
            script: "jq -r '[.Results[]?.Vulnerabilities[]?] | length' ${reportName}.json 2>/dev/null || echo unknown"
        ).trim()

        error("Trivy found ${found} blocking ${severity} findings in ${target}. " +
              "Fix them, or record an expiring exception in .trivyignore with an owner and a review date.")
    }

    echo "Trivy ${scanType} scan clean."
}
