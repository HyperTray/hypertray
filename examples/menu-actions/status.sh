#!/bin/bash
stamp="$(dirname "$0")/last-run"
if [[ -f "$stamp" ]]; then
    detail=$(/usr/bin/stat -f '%Sm' -t '%Y-%m-%d %H:%M:%S' "$stamp")
else
    detail="No clicks yet"
fi
cat <<JSON
{
  "text": "Demo",
  "menu": {
    "actions": [
      {"id": "report", "title": "Open local report in browser"},
      {"id": "disk", "title": "Check free disk space"},
      {"id": "toggle", "title": "Toggle demo mode"},
      {"id": "stamp", "title": "Record current time"},
      {"id": "timeout", "title": "Test 5-second timeout"},
      {"id": "fail", "title": "Test failure"}
    ],
    "items": [{"title": "Last recorded time", "detail": "$detail"}]
  }
}
JSON
