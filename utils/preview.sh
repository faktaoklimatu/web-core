#!/usr/bin/env bash
#
# Deploys the built site (_site) to a Firebase Hosting preview channel and
# keeps a single comment with the preview URL on the branch's open PR.
#
# Run from the web-core folder via `make deploy-preview`. On Travis this is the
# preview deploy step of .travis.global.yml (preview-* branches only); the
# pinned Firebase CLI is downloaded to ./firebase by its before_deploy step.
#
# Environment:
#   BRANCH             branch being deployed (set by the Makefile)
#   FIREBASE_PROJECT   Firebase project id (set by the Makefile from _config.yml)
#   FIREBASE_TOKEN     Firebase CI token (read by the Firebase CLI itself)
#   GITHUB_TOKEN       optional; GitHub token allowed to read PRs and write
#                      PR comments. Without it the URL is only printed.
#   FIREBASE_BIN       optional, defaults to ./firebase
#   TRAVIS_PULL_REQUEST, TRAVIS_REPO_SLUG, TRAVIS_COMMIT   provided by Travis

set -euo pipefail

if [ "${TRAVIS_PULL_REQUEST:-false}" != "false" ]; then
  echo "Pull request build (#${TRAVIS_PULL_REQUEST}), skipping preview deploy."
  exit 0
fi

: "${BRANCH:?BRANCH is not set}"
: "${FIREBASE_PROJECT:?FIREBASE_PROJECT is not set}"

FIREBASE_BIN="${FIREBASE_BIN:-./firebase}"
COMMIT="${TRAVIS_COMMIT:-$(git -C .. rev-parse HEAD)}"
EXPIRES="14d"
MARKER="<!-- firebase-preview -->"

# --- Channel name: lowercase letters, digits and hyphens, at most 40 chars ---

channel=$(printf '%s' "$BRANCH" \
  | tr '[:upper:]' '[:lower:]' \
  | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' \
  | cut -c1-40 \
  | sed -E 's/-+$//')
if [ -z "$channel" ] || [ "$channel" = "live" ]; then
  # "live" is Firebase's production channel and must never be overwritten.
  channel="branch-${channel:-preview}"
fi

# --- Deploy ---

echo "Deploying branch '$BRANCH' to preview channel '$channel' of project '$FIREBASE_PROJECT'..."
if ! deploy_json=$("$FIREBASE_BIN" hosting:channel:deploy "$channel" \
    --only preview --project "$FIREBASE_PROJECT" --expires "$EXPIRES" --json); then
  echo "Firebase deploy failed:" >&2
  printf '%s\n' "$deploy_json" >&2
  exit 1
fi

if [ "$(jq -r '.status' <<<"$deploy_json")" != "success" ]; then
  echo "Firebase deploy did not report success:" >&2
  printf '%s\n' "$deploy_json" >&2
  exit 1
fi

urls=$(jq -r '.result[].url' <<<"$deploy_json")
if [ -z "$urls" ]; then
  echo "Firebase deploy returned no preview URL:" >&2
  printf '%s\n' "$deploy_json" >&2
  exit 1
fi

echo "Preview URL(s):"
printf '  %s\n' $urls

# --- PR comment ---

if [ -z "${GITHUB_TOKEN:-}" ] || [ -z "${TRAVIS_REPO_SLUG:-}" ]; then
  echo "GITHUB_TOKEN or TRAVIS_REPO_SLUG is not set, not commenting on the pull request."
  exit 0
fi

gh_api() { # method path [json-body]
  local args=(-fsS -X "$1"
    -H "Authorization: Bearer $GITHUB_TOKEN"
    -H "Accept: application/vnd.github+json"
    -H "X-GitHub-Api-Version: 2022-11-28")
  if [ $# -ge 3 ]; then
    args+=(-H "Content-Type: application/json" --data "$3")
  fi
  curl "${args[@]}" "https://api.github.com$2"
}

owner=${TRAVIS_REPO_SLUG%%/*}
head=$(jq -rn --arg h "$owner:$BRANCH" '$h | @uri')
prs=$(gh_api GET "/repos/$TRAVIS_REPO_SLUG/pulls?state=open&head=$head&per_page=100" | jq -r '.[].number')

if [ -z "$prs" ]; then
  echo "No open pull request for branch '$BRANCH', nothing to comment on."
  exit 0
fi

# A single URL stays plain; several (one per hosting site) become a list.
if [ "$(wc -l <<<"$urls")" -eq 1 ]; then
  url_list=$urls
else
  url_list=$(printf -- '- %s\n' $urls)
fi
# expireTime is ISO 8601 in UTC (e.g. 2026-12-23T10:15:00.000Z) -> DD-MM-YYYY
expiry=$(jq -r '[.result[].expireTime] | first // empty
  | split("T")[0] | split("-") | "\(.[2])-\(.[1])-\(.[0])"' <<<"$deploy_json")
body=$(cat <<EOF
$MARKER
Preview:

$url_list

Expires: ${expiry:-in $EXPIRES}
EOF
)
payload=$(jq -n --arg body "$body" '{body: $body}')

for pr in $prs; do
  comment_id=""
  page=1
  while [ -z "$comment_id" ]; do
    comments=$(gh_api GET "/repos/$TRAVIS_REPO_SLUG/issues/$pr/comments?per_page=100&page=$page")
    [ "$(jq 'length' <<<"$comments")" -eq 0 ] && break
    comment_id=$(jq -r --arg m "$MARKER" \
      'map(select(.body | contains($m))) | first | .id // empty' <<<"$comments")
    page=$((page + 1))
  done

  if [ -n "$comment_id" ]; then
    gh_api PATCH "/repos/$TRAVIS_REPO_SLUG/issues/comments/$comment_id" "$payload" >/dev/null
    echo "Updated preview comment on PR #$pr."
  else
    gh_api POST "/repos/$TRAVIS_REPO_SLUG/issues/$pr/comments" "$payload" >/dev/null
    echo "Created preview comment on PR #$pr."
  fi
done
