/**
 * buildApp — compile, test and package an application.
 *
 * Supports Maven and Gradle so the same step works across services without
 * every Jenkinsfile duplicating tool-specific incantations.
 *
 *   buildApp(workingDir: 'application/ivolve-api', tool: 'maven', runTests: true)
 */
def call(Map config = [:]) {
    def workingDir = config.workingDir ?: '.'
    def tool       = (config.tool ?: 'maven').toLowerCase()
    def runTests   = config.get('runTests', true)
    def extraArgs  = config.extraArgs ?: ''

    dir(workingDir) {
        echo "Building with ${tool} in ${workingDir}"

        switch (tool) {
            case 'maven':
                // -B (batch) keeps the log readable; without it Maven emits
                // progress spinners that make CI output unusable.
                def goals = runTests ? 'clean verify' : 'clean package -DskipTests'
                sh "mvn -B ${goals} ${extraArgs}"
                break

            case 'gradle':
                def tasks = runTests ? 'clean build' : 'clean assemble -x test'
                sh "./gradlew --no-daemon ${tasks} ${extraArgs}"
                break

            case 'npm':
                // `npm ci` not `npm install`: it installs exactly the lockfile,
                // which is the difference between a reproducible build and a
                // build that works today and breaks tomorrow.
                sh 'npm ci'
                if (runTests) {
                    sh 'npm test'
                }
                break

            default:
                error "Unsupported build tool: ${tool}. Use maven, gradle or npm."
        }
    }
}
