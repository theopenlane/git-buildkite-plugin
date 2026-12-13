#!/usr/bin/env bash

PLUGIN_PREFIX="${PLUGIN_PREFIX:-BUILDKITE_PLUGIN_GIT_}"

run_source_commands() {
  run_indexed_commands "${PLUGIN_PREFIX}RUN" "$SOURCE_WORKSPACE" "source"
  run_indexed_commands "${PLUGIN_PREFIX}SOURCE_RUN" "$SOURCE_WORKSPACE" "source"
}

run_target_commands() {
  run_indexed_commands "${PLUGIN_PREFIX}TARGET_RUN" "$TARGET_WORKDIR" "target"
}

ensure_actionable_configuration() {
  local sync_count
  local target_command_count

  sync_count="$(list_entry_indexes "${PLUGIN_PREFIX}SYNC" | wc -l | tr -d ' ')"
  target_command_count="$(list_scalar_indexes "${PLUGIN_PREFIX}TARGET_RUN" | wc -l | tr -d ' ')"

  if [[ "$sync_count" -eq 0 && "$target_command_count" -eq 0 && -z "${BUILDKITE_PLUGIN_GIT_CHART_VERSION_ENV:-}" ]]; then
    warn "No sync entries, target-run commands, or chart-version-env configured; plugin may be a no-op"
  fi
}

handle_no_changes() {
  local fail_on_no_changes="${BUILDKITE_PLUGIN_GIT_FAIL_ON_NO_CHANGES:-false}"
  local notify="${BUILDKITE_PLUGIN_GIT_SLACK_NOTIFY_ON_NO_CHANGES:-false}"

  log "No staged changes detected"

  close_draft_prs_if_configured

  if is_true "$notify"; then
    send_slack_notification
  fi

  if is_true "$fail_on_no_changes"; then
    fail "No changes detected"
  fi
}

# run_automation is the workflow shared by the command and post-command hooks.
# The chart version bump, changelog entry, and docs only run once the sync has
# produced something to commit, so a build that changes nothing opens no PR.
run_automation() {
  if [[ -z "${BUILDKITE_PLUGIN_GIT_REPOSITORY:-}" ]]; then
    fail "repository is required"
  fi

  export SOURCE_WORKSPACE="${BUILDKITE_BUILD_CHECKOUT_PATH:-$PWD}"
  export SOURCE_DIRECTORY=""
  if [[ -n "${BUILDKITE_PLUGIN_GIT_SOURCE_DIRECTORY:-}" ]]; then
    SOURCE_DIRECTORY="$(resolve_workspace_path "${BUILDKITE_PLUGIN_GIT_SOURCE_DIRECTORY}")"
  fi

  export TARGET_REPOSITORY="${BUILDKITE_PLUGIN_GIT_REPOSITORY}"
  TARGET_REPOSITORY_SLUG="$(parse_repo_slug "$TARGET_REPOSITORY")"
  export TARGET_REPOSITORY_SLUG
  export CLEANUP_WORKDIR="${BUILDKITE_PLUGIN_GIT_CLEANUP:-true}"

  init_target_branch
  check_skip_existing_draft
  ensure_actionable_configuration

  download_configured_artifacts

  create_temp_workspace
  trap cleanup_workspace EXIT

  run_source_commands

  clone_and_checkout

  sync_entries
  run_target_commands
  update_chart_version
  stage_changes

  if git diff --cached --quiet; then
    export GIT_AUTOMATION_CHANGED_FILES=""
    export GIT_AUTOMATION_CHANGE_SUMMARY=""
    handle_no_changes
    return 0
  fi

  bump_chart_version
  update_chart_changelog
  generate_chart_docs

  collect_change_summary

  commit_changes
  push_changes
  close_draft_prs_if_configured
  create_or_update_pr
  comment_on_source_pr_if_configured
  send_slack_notification

  log "Automation complete"
}
