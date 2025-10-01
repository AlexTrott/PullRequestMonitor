# Pull Request Monitor

A Jenkins job that runs daily at 8am UTC to report on open pull requests via Slack, with smart draft handling and ready-for-review timing.

## Features

- 📊 Lists all open pull requests from configured repositories
- ⏱️ Shows how long PRs have been **ready for review** (excludes draft time)
- 🎯 Displays assignee information
- 📝 Distinguishes between draft and ready PRs
- 🔥 Emoji indicators for PR age (✅ fresh, 🔍 attention needed, ⚠️ warning, 🔥 critical)
- 💬 Beautiful Slack messages using Block Kit API with clickable links
- 🤖 Runs automatically every morning

## Key Behavior: Ready for Review Timing

**Important**: The "days open" counter is based on when the PR became **ready for review**, not when it was created.

- ✅ PR never drafted → counts from creation date
- ✅ PR converted from draft → counts from conversion date
- ✅ Currently draft PRs → shown as "Draft" with special handling
- ❌ Time spent in draft status does NOT count

This gives you accurate insight into how long PRs have been waiting for review!

## Prerequisites

- Ruby 3.4.2
- Bundler
- GitHub personal access token with `repo` scope
- Slack incoming webhook URL
- Jenkins with Ruby support

## Quick Start

### Local Testing

1. **Install Ruby 3.4.2:**
   ```bash
   # Using rbenv
   rbenv install 3.4.2
   rbenv local 3.4.2
   
   # Using rvm
   rvm install 3.4.2
   rvm use 3.4.2
   ```

2. **Install dependencies:**
   ```bash
   bundle install
   ```

3. **Set environment variables:**
   ```bash
   export GITHUB_TOKEN="your_github_token_here"
   export REPOSITORIES="owner/repo1,owner/repo2"
   export SLACK_WEBHOOK_URL="https://hooks.slack.com/services/YOUR/WEBHOOK/URL"
   ```

4. **Run the script:**
   ```bash
   ruby pr_monitor.rb
   # Or with bundler:
   bundle exec ruby pr_monitor.rb
   ```

### Slack Webhook Setup

1. **Create Slack App:**
   - Go to https://api.slack.com/apps
   - Click "Create New App" → "From scratch"
   - Name: "PR Monitor"
   - Select your workspace

2. **Enable Incoming Webhooks:**
   - In app settings, click "Incoming Webhooks"
   - Toggle "Activate Incoming Webhooks" to On
   - Click "Add New Webhook to Workspace"
   - Select the channel for PR reports
   - Click "Allow"

3. **Copy Webhook URL:**
   - Copy the webhook URL (starts with `https://hooks.slack.com/services/`)
   - Save this for Jenkins configuration

### Jenkins Setup

1. **Ensure Ruby 3.4.2 is installed on Jenkins agent:**
   ```bash
   # On Jenkins agent
   ruby --version  # Should show 3.4.2
   ```

2. **Add GitHub Token to Jenkins:**
   - Go to Jenkins → Manage Jenkins → Credentials
   - Add new "Secret text" credential
   - ID: `github-token-id`
   - Secret: Your GitHub personal access token

3. **Add Slack Webhook to Jenkins:**
   - Add new "Secret text" credential
   - ID: `slack-webhook-url`
   - Secret: Your Slack webhook URL

4. **Create Pipeline Job:**
   - New Item → Pipeline
   - Configure → Pipeline Definition: "Pipeline script from SCM"
   - SCM: Git
   - Repository URL: Your repo URL
   - Script Path: `Jenkinsfile`

5. **Configure Repositories:**
   - Edit `Jenkinsfile`
   - Update `REPOSITORIES` environment variable:
     ```groovy
     REPOSITORIES = 'your-org/repo1,your-org/repo2,your-org/repo3'
     ```

6. **Save and Test:**
   - Click "Build Now" to test
   - Check Slack channel for report
   - Review Jenkins console output for any errors

## Configuration

### Environment Variables

| Variable | Required | Description | Example |
|----------|----------|-------------|---------|
| `GITHUB_TOKEN` | Yes | GitHub personal access token | `ghp_xxxxxxxxxxxx` |
| `GITHUB_API_URL` | No | GitHub Enterprise API URL (omit for github.com) | `https://github.company.com/api/v3` |
| `REPOSITORIES` | Yes | Comma-separated list of repos | `owner/repo1,owner/repo2` |
| `SLACK_WEBHOOK_URL` | Yes | Slack incoming webhook URL | `https://hooks.slack.com/services/...` |
| `ENABLE_PR_THREADS` | No | Post each PR separately for threading | `true` or `false` (default) |
| `DRY_RUN` | No | Test without posting to Slack | `true` or `false` (default) |

### Creating a GitHub Token

1. Go to GitHub Settings → Developer settings → Personal access tokens → Tokens (classic)
2. Generate new token (classic)
3. Select scopes:
   - `repo` (Full control of private repositories)
4. Generate and copy the token
5. Store securely in Jenkins credentials

**Note**: The script needs access to the timeline API to determine when PRs became ready for review.

### GitHub Enterprise Setup

If you're using GitHub Enterprise, set the `GITHUB_API_URL` environment variable:

```bash
# For GitHub Enterprise
export GITHUB_API_URL="https://github.your-company.com/api/v3"

# For github.com (default - no need to set)
# Just omit GITHUB_API_URL
```

In your Jenkinsfile:
```groovy
environment {
    GITHUB_API_URL = 'https://github.your-company.com/api/v3'
}
```

## Slack Output Example

The report appears in Slack with rich formatting:

```
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
📊 Pull Request Report
Wednesday, October 01, 2025
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

🏢 myorg/backend-api
────────────────────────────

✅ #456: Add user authentication endpoint
👤 alice.smith → 🎯 bob.jones
⏱️ 2 days ready

⚠️ #457: Fix database connection timeout
👤 charlie.brown → 🎯 Unassigned
⏱️ 8 days ready

🏢 myorg/frontend-app
────────────────────────────

🔥 #123: Update: Migrate to React 18
👤 diana.prince → 🎯 eve.wilson
⏱️ 15 days ready

📝 #124: WIP: Refactor state management
👤 frank.castle → 🎯 diana.prince
⏱️ Draft

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
📈 Summary
Total Open PRs: 4 • Ready for Review: 3 • Drafts: 1 • ⚠️ Over 7 Days: 2
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
```

### Emoji Legend
- ✅ **Fresh** (0-3 days)
- 🔍 **Needs attention** (4-7 days)
- ⚠️ **Warning** (8-14 days)
- 🔥 **Critical** (15+ days)
- 📝 **Draft** (not yet ready for review)

## Troubleshooting

### "Authentication failed"
- Verify GITHUB_TOKEN is set correctly
- Check token has `repo` scope
- Ensure token hasn't expired
- Verify token has access to all configured repositories

### "Slack webhook failed"
- Confirm SLACK_WEBHOOK_URL is correct
- Test webhook manually:
  ```bash
  curl -X POST -H 'Content-type: application/json' \
    --data '{"text":"Test message"}' \
    YOUR_WEBHOOK_URL
  ```
- Check if Slack app was removed or webhook was revoked

### "Days count seems incorrect"
- This is likely correct! Remember: the counter is based on **ready for review** time
- Draft time is excluded from the count
- Check GitHub PR timeline to verify when it became ready

### "Ruby version mismatch"
- Ensure Ruby 3.4.2 is installed on Jenkins agent
- Use rbenv or rvm to manage Ruby versions
- Update Jenkinsfile if using different version manager

### Jenkins job not triggering
- Check Jenkins system time is UTC
- Verify cron syntax: `0 8 * * *` (8am UTC daily)
- Check Jenkins has sufficient agents available
- Review Jenkins system logs

## Customization

### Change schedule
Edit the cron trigger in `Jenkinsfile`:
```groovy
triggers {
    cron('0 8 * * *')  // Daily at 8am UTC
}
```

Common schedules:
- `0 8 * * *` - Daily at 8am UTC
- `0 8 * * 1-5` - Weekdays at 8am UTC
- `0 8,14 * * *` - Daily at 8am and 2pm UTC
- `0 8 * * 1` - Mondays only at 8am UTC

### Change emoji thresholds
Edit `age_emoji` method in `pr_monitor.rb`:
```ruby
def age_emoji(days)
  return '🔥' if days > 14  # Critical: 14+ days
  return '⚠️' if days > 7   # Warning: 7-14 days
  return '🔍' if days > 3   # Attention: 3-7 days
  '✅'                       # Fresh: 0-3 days
end
```

### Include/exclude draft PRs
Current behavior: Drafts are included but marked specially

To exclude drafts completely:
```ruby
# In fetch_and_process_pull_requests method
prs.reject(&:draft).map do |pr|
  # ... rest of code
end
```

### Add custom filters
Filter by label, author, or age:
```ruby
# Only PRs older than 5 days
prs.select { |pr| pr[:days_ready] > 5 }

# Only PRs by specific author
prs.select { |pr| pr[:author] == 'specific-user' }

# Only PRs with specific label
prs.select { |pr| pr.labels.any? { |l| l.name == 'urgent' } }
```

## Security Best Practices

- ✅ Never commit tokens or webhooks to version control
- ✅ Use Jenkins credentials for sensitive data
- ✅ Rotate tokens every 90 days
- ✅ Use minimum required token scope (`repo:read`)
- ✅ Monitor webhook usage in Slack app settings
- ✅ Review token activity regularly in GitHub settings
- ✅ Use workspace Slack apps (not user tokens)

## How It Works: Draft Detection

The script uses GitHub's Timeline API to accurately track PR lifecycle:

1. **Fetch open PRs** from configured repositories
2. **Check if currently draft** using `draft` boolean field
3. **Query timeline** for `ready_for_review` events
4. **Calculate age** from most recent ready event (or creation if never draft)
5. **Format and send** to Slack with appropriate emoji and status

This ensures the "days open" counter reflects actual review time, not just PR existence time.

## License

MIT