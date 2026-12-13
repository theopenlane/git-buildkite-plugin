#!/usr/bin/env bats

@test "load_template converts escaped newline sequences in substitutions" {
  template_file="$BATS_TEST_TMPDIR/template.md"
  cat > "$template_file" <<'TPL'
## Changes
{{CHANGE_SUMMARY}}
TPL

  source hooks/lib/templates.sh
  rendered=$(load_template "$template_file" "CHANGE_SUMMARY=\\n- first\\n- second")

  [[ "$rendered" == *$'\n- first\n- second'* ]]
  [[ "$rendered" != *"\\n- first\\n- second"* ]]
}

@test "render_template_file injects common build variables" {
  template_file="$BATS_TEST_TMPDIR/template.md"
  cat > "$template_file" <<'TPL'
Build: {{BUILD_NUMBER}}
Repo: {{SOURCE_REPO}}
PR: {{TARGET_PR_URL}}
TPL

  export BUILDKITE_BUILD_NUMBER=42
  export BUILDKITE_REPO="git@github.com:theopenlane/core.git"
  export TARGET_PR_URL="https://github.com/theopenlane/openlane-infra/pull/123"

  source hooks/lib/common.sh
  source hooks/lib/templates.sh

  rendered=$(render_template_file "$template_file" "pr")

  [[ "$rendered" == *"Build: 42"* ]]
  [[ "$rendered" == *"Repo: theopenlane/core"* ]]
  [[ "$rendered" == *"PR: https://github.com/theopenlane/openlane-infra/pull/123"* ]]
}

@test "SOURCE_LINK is a PR link when build is from a pull request" {
  template_file="$BATS_TEST_TMPDIR/template.md"
  cat > "$template_file" <<'TPL'
Source: {{SOURCE_LINK}}
PR_URL: {{SOURCE_PR_URL}}
TPL

  export BUILDKITE_REPO="git@github.com:theopenlane/core.git"
  export BUILDKITE_PULL_REQUEST="42"
  export BUILDKITE_COMMIT="abc123def456"

  source hooks/lib/common.sh
  source hooks/lib/templates.sh

  rendered=$(render_template_file "$template_file" "pr")

  [[ "$rendered" == *"[PR #42](https://github.com/theopenlane/core/pull/42)"* ]]
  [[ "$rendered" == *"PR_URL: https://github.com/theopenlane/core/pull/42"* ]]
}

@test "SOURCE_LINK is a commit link when build is from main" {
  template_file="$BATS_TEST_TMPDIR/template.md"
  cat > "$template_file" <<'TPL'
Source: {{SOURCE_LINK}}
Commit_URL: {{SOURCE_COMMIT_URL}}
Commit_Full: {{SOURCE_COMMIT_FULL}}
TPL

  export BUILDKITE_REPO="git@github.com:theopenlane/core.git"
  export BUILDKITE_PULL_REQUEST="false"
  export BUILDKITE_COMMIT="abc123def456abcd"

  source hooks/lib/common.sh
  source hooks/lib/templates.sh

  rendered=$(render_template_file "$template_file" "pr")

  [[ "$rendered" == *"[abc123de](https://github.com/theopenlane/core/commit/abc123def456abcd)"* ]]
  [[ "$rendered" == *"Commit_URL: https://github.com/theopenlane/core/commit/abc123def456abcd"* ]]
  [[ "$rendered" == *"Commit_Full: abc123def456abcd"* ]]
}

@test "SOURCE_LINK is empty when repo and commit are unset" {
  template_file="$BATS_TEST_TMPDIR/template.md"
  cat > "$template_file" <<'TPL'
Source: {{SOURCE_LINK}}
TPL

  unset BUILDKITE_REPO
  unset BUILDKITE_PULL_REQUEST
  unset BUILDKITE_COMMIT

  source hooks/lib/common.sh
  source hooks/lib/templates.sh

  rendered=$(render_template_file "$template_file" "pr")

  [[ "$rendered" == *"Source: "* ]]
  [[ "$rendered" != *"github.com"* ]]
}

@test "BUILD_URL is injected as a link variable" {
  template_file="$BATS_TEST_TMPDIR/template.md"
  cat > "$template_file" <<'TPL'
Build: [Build #{{BUILD_NUMBER}}]({{BUILD_URL}})
TPL

  export BUILDKITE_BUILD_NUMBER=77
  export BUILDKITE_BUILD_URL="https://buildkite.com/theopenlane/core/builds/77"

  source hooks/lib/common.sh
  source hooks/lib/templates.sh

  rendered=$(render_template_file "$template_file" "pr")

  [[ "$rendered" == *"[Build #77](https://buildkite.com/theopenlane/core/builds/77)"* ]]
}

@test "automation_kind is default without the helm-sync preset" {
  unset BUILDKITE_PLUGIN_GIT_PRESET
  export BUILDKITE_PLUGIN_GIT_PR_DRAFT=true

  source hooks/lib/common.sh
  source hooks/lib/templates.sh

  [ "$(automation_kind)" = "default" ]
  [ "$(BUILDKITE_BUILD_NUMBER=7 default_pr_title)" = "Automated update from Buildkite build #7" ]
  [ "$(BUILDKITE_BUILD_NUMBER=7 default_commit_message)" = "chore: automated update from Buildkite build #7" ]
}

@test "helm-sync draft step defaults to the draft templates" {
  export BUILDKITE_PLUGIN_GIT_PRESET=helm-sync
  export BUILDKITE_PLUGIN_GIT_CHART_NAME=fastlane
  export BUILDKITE_PLUGIN_GIT_PR_DRAFT=true
  export BUILDKITE_PULL_REQUEST=12
  export BUILDKITE_REPO="git@github.com:theopenlane/fastlane.git"
  unset BUILDKITE_PLUGIN_GIT_CHART_VERSION_ENV

  source hooks/lib/common.sh
  source hooks/lib/templates.sh

  [ "$(automation_kind)" = "draft" ]
  [ "$(render_template_inline "$(default_pr_title)" pr)" = "🚧 DRAFT: fastlane chart update from PR #12" ]
  [[ "$(default_commit_message)" == "chore: draft config changes from PR #12"* ]]
  [[ "$(default_pr_body)" == "## Helm Chart Update"* ]]
  [[ "$(default_source_comment)" == "## Related Infrastructure Changes"* ]]
}

@test "helm-sync update step defaults to the update templates" {
  export BUILDKITE_PLUGIN_GIT_PRESET=helm-sync
  export BUILDKITE_PLUGIN_GIT_CHART_NAME=fastlane
  export BUILDKITE_BUILD_NUMBER=80
  unset BUILDKITE_PLUGIN_GIT_PR_DRAFT
  unset BUILDKITE_PLUGIN_GIT_CHART_VERSION_ENV

  source hooks/lib/common.sh
  source hooks/lib/templates.sh

  [ "$(automation_kind)" = "update" ]
  [ "$(render_template_inline "$(default_pr_title)" pr)" = "🤖 Update fastlane chart (Build #80)" ]
  [[ "$(default_commit_message)" == "chore: finalize config changes after merge"* ]]
  [ "$(default_source_comment)" = "Automated downstream PR created: {{TARGET_PR_URL}}" ]
}

@test "helm-sync release step defaults to the release templates" {
  export BUILDKITE_PLUGIN_GIT_PRESET=helm-sync
  export BUILDKITE_PLUGIN_GIT_CHART_NAME=fastlane
  export BUILDKITE_PLUGIN_GIT_CHART_VERSION_ENV=BUILDKITE_TAG
  export BUILDKITE_PLUGIN_GIT_PR_DRAFT=true
  export BUILDKITE_TAG=v1.2.3

  source hooks/lib/common.sh
  source hooks/lib/templates.sh

  [ "$(automation_kind)" = "release" ]
  [ "$(render_template_inline "$(default_pr_title)" pr)" = "🚀 Release fastlane v1.2.3" ]
  [[ "$(default_commit_message)" == "release: update to v1.2.3"* ]]
  [[ "$(default_pr_body)" == "## Release v1.2.3"* ]]
}

@test "chart-version-env with an empty variable is not a release step" {
  export BUILDKITE_PLUGIN_GIT_PRESET=helm-sync
  export BUILDKITE_PLUGIN_GIT_CHART_VERSION_ENV=BUILDKITE_TAG
  unset BUILDKITE_TAG
  unset BUILDKITE_PLUGIN_GIT_PR_DRAFT

  source hooks/lib/common.sh
  source hooks/lib/templates.sh

  [ "$(automation_kind)" = "update" ]
}

@test "resolve_template_path prefers the workspace and falls back to the plugin" {
  export BUILDKITE_BUILD_CHECKOUT_PATH="$BATS_TEST_TMPDIR/workspace"
  unset SOURCE_WORKSPACE
  mkdir -p "$BUILDKITE_BUILD_CHECKOUT_PATH/templates/github"

  source hooks/lib/common.sh
  source hooks/lib/templates.sh

  bundled="$(resolve_template_path templates/github/release-pr.md)"
  [ -f "$bundled" ]
  [[ "$bundled" != "$BUILDKITE_BUILD_CHECKOUT_PATH"* ]]

  touch "$BUILDKITE_BUILD_CHECKOUT_PATH/templates/github/release-pr.md"
  [ "$(resolve_template_path templates/github/release-pr.md)" = "$BUILDKITE_BUILD_CHECKOUT_PATH/templates/github/release-pr.md" ]

  [ "$(resolve_template_path missing.md)" = "$BUILDKITE_BUILD_CHECKOUT_PATH/missing.md" ]
}
