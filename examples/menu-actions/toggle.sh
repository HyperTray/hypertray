#!/bin/bash
set -e
flag="$(dirname "$0")/demo-mode"
if [[ -f "$flag" ]]; then
    /bin/rm "$flag"
    echo 'status: Demo mode off'
else
    /usr/bin/touch "$flag"
    echo 'status: Demo mode on'
fi
