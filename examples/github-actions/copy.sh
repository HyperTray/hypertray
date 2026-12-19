#!/bin/bash
set -eo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
repo=astral-sh/uv
workflow=82881044
id=$(gh run list -R "$repo" -w "$workflow" -L 1 --json databaseId --jq '.[0].databaseId // empty')
if [[ ! $id =~ ^[0-9]+$ ]]; then
    echo "No runs found" >&2
    exit 1
fi
printf '%s' "https://github.com/$repo/actions/runs/$id" | /usr/bin/pbcopy
echo 'status: Link copied to clipboard'
