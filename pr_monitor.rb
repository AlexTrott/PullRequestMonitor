#!/usr/bin/env ruby
# frozen_string_literal: true

require 'octokit'
require 'slack-ruby-block-kit'
require 'net/http'
require 'json'
require 'time'

# Pull Request Monitor
# Fetches open PRs from GitHub and sends formatted reports to Slack
class PRMonitor
  def initialize
    @github_token = ENV['GITHUB_TOKEN']
    @github_api_url = ENV['GITHUB_API_URL'] # For GitHub Enterprise
    @repositories = ENV.fetch('REPOSITORIES', '').split(',').map(&:strip)
    @slack_webhook_url = ENV['SLACK_WEBHOOK_URL']
    @dry_run = ENV['DRY_RUN']&.match?(/^(true|1|yes)$/i)
    @enable_threading = ENV['ENABLE_PR_THREADS']&.match?(/^(true|1|yes)$/i)

    validate_configuration!

    # Configure Octokit client
    client_options = { access_token: @github_token }
    client_options[:api_endpoint] = @github_api_url if @github_api_url && !@github_api_url.empty?

    @client = Octokit::Client.new(client_options)
    @client.auto_paginate = true
  end

  def run
    puts '🚀 Starting PR Monitor...'
    mode = if @dry_run
             'DRY RUN (no Slack post)'
           elsif @enable_threading
             'Live (Separate messages per PR)'
           else
             'Live (Single message)'
           end
    puts "🔍 Mode: #{mode}"
    puts "📦 Monitoring #{@repositories.size} repositories"

    all_prs = []

    @repositories.each do |repo|
      begin
        puts "🔍 Fetching PRs from #{repo}..."
        prs = fetch_pull_requests(repo)
        all_prs.concat(prs)
        puts "  ✓ Found #{prs.size} open PR(s)"
      rescue Octokit::NotFound
        puts "  ⚠️  Repository not found: #{repo}"
      rescue Octokit::Unauthorized
        puts "  ⚠️  Authentication failed for #{repo}"
        raise
      rescue StandardError => e
        puts "  ⚠️  Error fetching PRs from #{repo}: #{e.message}"
      end
    end

    if all_prs.empty?
      puts '✨ No open pull requests found!'
      send_empty_report
    else
      puts "📊 Processing #{all_prs.size} total PR(s)..."
      send_report(all_prs)
    end

    puts '✅ PR Monitor completed successfully'
  end

  private

  def validate_configuration!
    errors = []
    errors << 'GITHUB_TOKEN environment variable is required' if @github_token.nil? || @github_token.empty?
    errors << 'REPOSITORIES environment variable is required' if @repositories.empty?

    # Slack webhook only required in live mode
    unless @dry_run
      if @slack_webhook_url.nil? || @slack_webhook_url.empty?
        errors << 'SLACK_WEBHOOK_URL environment variable is required (or set DRY_RUN=true)'
      end
    end

    return if errors.empty?

    puts '❌ Configuration errors:'
    errors.each { |error| puts "  - #{error}" }
    exit 1
  end

  def fetch_pull_requests(repo)
    pulls = @client.pull_requests(repo, state: 'open')

    pulls.map do |pr|
      ready_time = calculate_ready_time(repo, pr)
      days_ready = calculate_days_since(ready_time)

      {
        repo: repo,
        number: pr.number,
        title: pr.title,
        url: pr.html_url,
        author: pr.user.login,
        assignees: pr.assignees.map(&:login),
        draft: pr.draft,
        created_at: pr.created_at,
        ready_at: ready_time,
        days_ready: days_ready
      }
    end
  end

  def calculate_ready_time(repo, pr)
    # If the PR is currently a draft, it's not ready yet
    return nil if pr.draft

    # Try to find when the PR became ready for review
    begin
      timeline = @client.issue_timeline(repo, pr.number)

      # Look for the most recent 'ready_for_review' event
      ready_events = timeline.select { |event| event.event == 'ready_for_review' }

      if ready_events.any?
        # Use the most recent ready_for_review event
        ready_events.last.created_at
      else
        # If no ready_for_review event, the PR was never a draft
        pr.created_at
      end
    rescue StandardError => e
      puts "  ⚠️  Could not fetch timeline for PR ##{pr.number}: #{e.message}"
      # Fallback to creation date
      pr.created_at
    end
  end

  def calculate_days_since(time)
    return 0 if time.nil?

    ((Time.now - time) / (24 * 60 * 60)).floor
  end

  def age_emoji(days)
    return '🔥' if days >= 15  # Critical: 15+ days
    return '⚠️' if days >= 8   # Warning: 8-14 days
    return '🔍' if days >= 4   # Attention: 4-7 days
    '✅'                        # Fresh: 0-3 days
  end

  def send_empty_report
    blocks = Slack::BlockKit.blocks do |b|
      b.header(text: '📊 Pull Request Report')

      b.section do |s|
        s.mrkdwn(text: "_#{Time.now.strftime('%A, %B %d, %Y')}_")
      end

      b.divider

      b.section do |s|
        s.mrkdwn(text: '✨ *No open pull requests found!*\n\nAll caught up! 🎉')
      end
    end

    post_to_slack(blocks)
  end

  def send_report(all_prs)
    # Calculate summary statistics
    total_prs = all_prs.size
    ready_prs = all_prs.reject { |pr| pr[:draft] }.size
    draft_prs = all_prs.count { |pr| pr[:draft] }
    old_prs = all_prs.count { |pr| !pr[:draft] && pr[:days_ready] >= 8 }

    # Choose posting method based on configuration
    if @enable_threading
      send_separate_messages(all_prs, total_prs, ready_prs, draft_prs, old_prs)
    else
      send_single_message(all_prs, total_prs, ready_prs, draft_prs, old_prs)
    end
  end

  def send_single_message(all_prs, total_prs, ready_prs, draft_prs, old_prs)
    # Group PRs by repository
    prs_by_repo = all_prs.group_by { |pr| pr[:repo] }

    # Build Slack blocks using BlockKit DSL
    blocks = Slack::BlockKit.blocks do |b|
      # Header
      b.header(text: '📊 Pull Request Report')

      b.section do |s|
        s.mrkdwn(text: "_#{Time.now.strftime('%A, %B %d, %Y')}_")
      end

      b.divider

      # PRs by repository
      prs_by_repo.each do |repo, prs|
        b.section do |s|
          s.mrkdwn(text: "🏢 *#{repo}* (#{prs.size} open PR#{'s' if prs.size != 1})")
        end

        prs.each do |pr|
          add_pr_blocks(b, pr)
        end

        b.divider
      end

      # Summary statistics
      summary_parts = [
        "Total Open PRs: #{total_prs}",
        "Ready for Review: #{ready_prs}"
      ]
      summary_parts << "Drafts: #{draft_prs}" if draft_prs.positive?
      summary_parts << "⚠️ Over 7 Days: #{old_prs}" if old_prs.positive?

      b.section do |s|
        s.mrkdwn(text: "📈 *Summary*\n#{summary_parts.join(' • ')}")
      end
    end

    post_to_slack(blocks)
  end

  def send_separate_messages(all_prs, total_prs, ready_prs, draft_prs, old_prs)
    # Group PRs by repository
    prs_by_repo = all_prs.group_by { |pr| pr[:repo] }

    # Build summary message
    summary_parts = [
      "Total Open PRs: #{total_prs}",
      "Ready for Review: #{ready_prs}"
    ]
    summary_parts << "Drafts: #{draft_prs}" if draft_prs.positive?
    summary_parts << "⚠️ Over 7 Days: #{old_prs}" if old_prs.positive?

    summary_blocks = Slack::BlockKit.blocks do |b|
      b.header(text: '📊 Pull Request Report')

      b.section do |s|
        s.mrkdwn(text: "_#{Time.now.strftime('%A, %B %d, %Y')}_")
      end

      b.section do |s|
        s.mrkdwn(text: "📈 *Summary*\n#{summary_parts.join(' • ')}")
      end

      b.divider
    end

    # Post summary message
    post_to_slack(summary_blocks)
    sleep(0.5) # Brief pause to ensure message order

    # Post each PR as a separate message
    prs_by_repo.each do |repo, prs|
      prs.each do |pr|
        post_pr_message(pr, repo)
        sleep(0.3) # Brief pause between messages to avoid rate limits
      end
    end

    puts "✅ Posted #{all_prs.size} PRs as separate messages"
  end

  def post_pr_message(pr, repo)
    emoji = pr[:draft] ? '📝' : age_emoji(pr[:days_ready])

    # Author and assignees
    assignee_text = pr[:assignees].empty? ? 'Unassigned' : pr[:assignees].join(', ')
    context_text = "👤 #{pr[:author]} → 🎯 #{assignee_text}"

    # Days ready
    days_text = if pr[:draft]
                  '⏱️ Draft'
                elsif pr[:days_ready].zero?
                  '⏱️ Ready today'
                elsif pr[:days_ready] == 1
                  '⏱️ 1 day ready'
                else
                  "⏱️ #{pr[:days_ready]} days ready"
                end

    # Build PR message blocks
    pr_blocks = Slack::BlockKit.blocks do |b|
      b.section do |s|
        s.mrkdwn(text: "#{emoji} *<#{pr[:url]}|##{pr[:number]}: #{pr[:title]}>*")
      end

      # b.rich_text do |rt|
      #   rt.rich_text_section do |rts|
      #     # rts.text(text: "👤 #{pr[:author]}\n")
      #     # rts.text(text: "🎯 #{assignee_text}\n")
      #     # rts.text(text: "#{days_text}")
      #     rts.text(text: "👤 #{pr[:author]} ∙ 🎯 #{assignee_text} ∙ #{days_text}")
      #   end
      # end

      b.context do |c|
        c.mrkdwn(text: "👤 *#{pr[:author]}*\n🎯 *#{assignee_text}*\n*#{days_text}*")
      end

      b.actions do |a|
        a.button(text: '👁️ View PR', url: pr[:url], action_id: "view_pr_#{pr[:number]}", style: 'primary')
        a.button(text: '📄 View Files', url: "#{pr[:url]}/files", action_id: "view_files_#{pr[:number]}")
      end
      
      b.divider

    end

    post_to_slack(pr_blocks)
  rescue StandardError => e
    puts "  ⚠️  Failed to post PR ##{pr[:number]}: #{e.message}"
  end

  def add_pr_blocks(builder, pr)
    emoji = pr[:draft] ? '📝' : age_emoji(pr[:days_ready])
    pr_text = "#{emoji} *<#{pr[:url]}|##{pr[:number]}: #{pr[:title]}>*"

    # Author and assignees
    assignee_text = pr[:assignees].empty? ? 'Unassigned' : pr[:assignees].join(', ')
    context_text = "👤 #{pr[:author]} → 🎯 #{assignee_text}"

    # Days ready
    days_text = if pr[:draft]
                  '⏱️ Draft'
                elsif pr[:days_ready].zero?
                  '⏱️ Ready today'
                elsif pr[:days_ready] == 1
                  '⏱️ 1 day ready'
                else
                  "⏱️ #{pr[:days_ready]} days ready"
                end

    # PR title section
    builder.section do |s|
      s.mrkdwn(text: pr_text)
    end

    # Context (author, assignee, days)
    # builder.context do |c|
    #   c.mrkdwn(text: "#{context_text} • #{days_text}")
    # end

    builder.context do |c|
      c.mrkdwn(text: "👤 #{pr[:author]}")
    end

    builder.context do |c|
      c.mrkdwn(text: "🎯 #{assignee_text}")
    end

    builder.context do |c|
      c.mrkdwn(text: "#{days_text}")
    end

    # Action buttons
    builder.actions do |a|
      a.button(text: '👁️ View PR', url: pr[:url], action_id: "view_pr_#{pr[:number]}", style: 'primary')
      a.button(text: '📄 View Files', url: "#{pr[:url]}/files", action_id: "view_files_#{pr[:number]}")
    end
  end

  def post_to_slack(blocks)
    # Convert BlockKit blocks to Slack webhook payload format
    payload = {
      text: 'PR Monitor Report',
      blocks: blocks.as_json
    }

    if @dry_run
      puts "\n" + '=' * 80
      puts 'DRY RUN - Slack Payload:'
      puts '=' * 80
      puts JSON.pretty_generate(payload)
      puts '=' * 80
      puts "\n✅ Dry run completed - no message sent to Slack"
      return
    end

    uri = URI.parse(@slack_webhook_url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true

    request = Net::HTTP::Post.new(uri.request_uri)
    request['Content-Type'] = 'application/json'
    request.body = payload.to_json

    response = http.request(request)

    if response.code == '200'
      puts '✅ Successfully posted report to Slack'
    else
      puts "❌ Failed to post to Slack: #{response.code} #{response.message}"
      puts "   Response: #{response.body}"
      exit 1
    end
  rescue StandardError => e
    puts "❌ Error posting to Slack: #{e.message}"
    exit 1
  end
end

# Run the monitor
if __FILE__ == $PROGRAM_NAME
  monitor = PRMonitor.new
  monitor.run
end
