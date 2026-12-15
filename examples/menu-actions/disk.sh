#!/bin/bash
set -eo pipefail
free=$(/bin/df -h / | /usr/bin/awk 'NR == 2 { print $4 }')
test -n "$free"
printf 'status: %s available on /\n' "$free"
