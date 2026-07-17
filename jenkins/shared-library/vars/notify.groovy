/**
 * notify — one place that decides what a build outcome looks like everywhere.
 *
 * Centralising it means changing the channel, adding an email route, or
 * switching to a different chat tool is one edit here rather than an edit in
 * every Jenkinsfile in the organisation.
 */
def call(Map config = [:]) {
    def status  = (config.status ?: 'success').toLowerCase()
    def message = config.message ?: "${env.JOB_NAME} #${env.BUILD_NUMBER}"
    def channel = config.channel ?: '#platform-ci'

    def colour = [
        success : 'good',
        failure : 'danger',
        unstable: 'warning',
        aborted : '#808080'
    ].get(status, '#439FE0')

    def icon = [
        success : ':white_check_mark:',
        failure : ':x:',
        unstable: ':warning:',
        aborted : ':black_square_for_stop:'
    ].get(status, ':information_source:')

    def duration = currentBuild.durationString.replace(' and counting', '')

    def text = """${icon} *${env.JOB_NAME}* #${env.BUILD_NUMBER}
${message}
Duration: ${duration}
<${env.BUILD_URL}|Open build>"""

    // A broken notifier must never turn a good build red.
    try {
        slackSend(channel: channel, color: colour, message: text)
    } catch (Exception e) {
        echo "Notification failed (build result unaffected): ${e.message}"
    }
}
