pipeline {
    agent any
    
    // Run every day at 8:00 AM UTC
    triggers {
        cron('0 8 * * *')
    }
    
    environment {
        // Bind GitHub token from Jenkins credentials
        GITHUB_TOKEN = credentials('github-token-id')

        // GitHub Enterprise API URL (optional - omit for github.com)
        // For GitHub Enterprise, set to: https://github.your-company.com/api/v3
        GITHUB_API_URL = 'https://github.enterprise.example.com/api/v3'

        // Bind Slack webhook URL from Jenkins credentials
        SLACK_WEBHOOK_URL = credentials('slack-webhook-url')

        // Configure repositories to monitor
        REPOSITORIES = 'owner/repo1,owner/repo2'

        // Enable separate messages per PR for threading (optional)
        // ENABLE_PR_THREADS = 'true'
    }
    
    stages {
        stage('Setup Ruby') {
            steps {
                echo 'Ensuring Ruby 3.4.2 is available...'
                sh '''
                    # Check Ruby version
                    ruby --version
                    
                    # Verify we have Ruby 3.4.2 or fail with helpful message
                    RUBY_VERSION=$(ruby --version | grep -oE '[0-9]+\\.[0-9]+\\.[0-9]+' | head -1)
                    if [ "$RUBY_VERSION" != "3.4.2" ]; then
                        echo "Warning: Expected Ruby 3.4.2 but found $RUBY_VERSION"
                        echo "Attempting to switch to Ruby 3.4.2..."
                        
                        # Try rbenv if available
                        if command -v rbenv &> /dev/null; then
                            rbenv local 3.4.2 || rbenv global 3.4.2 || echo "Could not switch Ruby version with rbenv"
                        fi
                        
                        # Try rvm if available
                        if command -v rvm &> /dev/null; then
                            source ~/.rvm/scripts/rvm
                            rvm use 3.4.2 || echo "Could not switch Ruby version with rvm"
                        fi
                    fi
                '''
            }
        }
        
        stage('Install Dependencies') {
            steps {
                echo 'Installing Ruby dependencies...'
                sh '''
                    bundle install --path vendor/bundle
                '''
            }
        }
        
        stage('Run PR Monitor') {
            steps {
                echo 'Fetching open pull requests and sending to Slack...'
                sh '''
                    bundle exec ruby pr_monitor.rb
                '''
            }
        }
    }
    
    post {
        success {
            echo '✅ PR Monitor completed successfully - Report sent to Slack'
        }
        failure {
            echo '❌ PR Monitor failed - check logs above'
            // Optionally send a failure notification to Slack
            sh '''
                curl -X POST -H 'Content-type: application/json' \
                --data '{"text":"⚠️ PR Monitor Jenkins job failed. Check the logs."}' \
                ${SLACK_WEBHOOK_URL} || true
            '''
        }
        always {
            // Clean up workspace
            cleanWs(cleanWhenNotBuilt: false,
                    deleteDirs: true,
                    disableDeferredWipeout: true)
        }
    }
}