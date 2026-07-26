/**
 * runSonarScan — submit static analysis to SonarQube.
 *
 * This step only submits. The build is blocked (or not) by the separate
 * `waitForQualityGate` step in the Jenkinsfile, because Sonar computes the
 * gate asynchronously — polling for it here would put the wait in the wrong
 * place and hold the analysis connection open.
 */
def call(Map config = [:]) {
    def workingDir  = config.workingDir ?: '.'
    def projectKey  = config.projectKey ?: error('projectKey is required')
    def serverName  = config.serverName ?: 'sonarqube'
    def sources     = config.sources ?: 'src/main'
    def tests       = config.tests ?: 'src/test'
    def coverageXml = config.coverageXml ?: 'target/site/jacoco/jacoco.xml'

    dir(workingDir) {
        withSonarQubeEnv(serverName) {
            // Branch and pull-request keys let Sonar scope the gate to *new
            // code*. That is what makes the gate enforceable: legacy debt does
            // not block today's fix, but nothing new may make the code worse.
            def scopeArgs = env.CHANGE_ID
                ? "-Dsonar.pullrequest.key=${env.CHANGE_ID} " +
                  "-Dsonar.pullrequest.branch=${env.CHANGE_BRANCH} " +
                  "-Dsonar.pullrequest.base=${env.CHANGE_TARGET}"
                : "-Dsonar.branch.name=${env.GIT_BRANCH_NAME ?: 'main'}"

            if (fileExists('pom.xml')) {
                sh """
                    mvn -B sonar:sonar \\
                        -Dsonar.projectKey=${projectKey} \\
                        -Dsonar.coverage.jacoco.xmlReportPaths=${coverageXml} \\
                        ${scopeArgs}
                """
            } else {
                sh """
                    sonar-scanner \\
                        -Dsonar.projectKey=${projectKey} \\
                        -Dsonar.sources=${sources} \\
                        -Dsonar.tests=${tests} \\
                        -Dsonar.javascript.lcov.reportPaths=coverage/lcov.info \\
                        ${scopeArgs}
                """
            }
        }
    }
}
