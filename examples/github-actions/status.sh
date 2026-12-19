#!/bin/bash
set -eo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
repo=astral-sh/uv
workflow=82881044
gh run list -R "$repo" -w "$workflow" -L 3 \
  --json number,headBranch,status,conclusion,createdAt \
  --jq '
  def state:
    if .status == "in_progress" then ["Running", "clock"]
    elif .status != "completed" then [.status, "clock"]
    elif .conclusion == "success" then ["Passed", "circle-check"]
    elif .conclusion == "failure" then ["Failed", "circle-x"]
    else [.conclusion, "circle-minus"] end;
  if length == 0 then {text:"No runs"}
  else {
    text: (.[0] | state[0]),
    menu: {
      text: "Latest workflow runs",
      actions: [
        {id:"failed", title:"Open latest failed run"},
        {id:"copy", title:"Copy latest run link"}
      ],
      items: map({
        title: ("#" + (.number|tostring) + " · " + state[0]),
        detail: .headBranch, icon: state[1], timestamp: .createdAt
      })
    }
  } end'
