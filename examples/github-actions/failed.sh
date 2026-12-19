#!/bin/bash
set -eo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
repo=astral-sh/uv
workflow=82881044
id=$(gh run list -R "$repo" -w "$workflow" -L 1 --status failure --json databaseId --jq '.[0].databaseId // empty')
if [[ ! $id =~ ^[0-9]+$ ]]; then
    echo "No failed runs found" >&2
    exit 1
fi
/usr/bin/open "https://github.com/$repo/actions/runs/$id"
