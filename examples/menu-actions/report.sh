#!/bin/bash
set -e
dir="$(dirname "$0")"
mode=Off
[[ -f "$dir/demo-mode" ]] && mode=On
cat > "$dir/report.html" <<HTML
<!doctype html>
<html lang="en"><meta charset="utf-8"><title>HyperTray · Local report</title>
<style>
:root{color-scheme:light dark}body{font:17px system-ui;margin:14vh auto;padding:24px;max-width:560px}
small{color:#168b76;font-weight:650;letter-spacing:.1em}h1{font-size:38px;letter-spacing:-.04em}
p{display:flex;justify-content:space-between;border-top:1px solid #8885;padding-top:16px}
</style>
<small>HYPERTRAY / LOCAL DEMO</small><h1>Script menu report</h1>
<p>Demo mode <strong>$mode</strong></p>
<p>Generated <strong>$(date '+%Y-%m-%d %H:%M:%S')</strong></p>
</html>
HTML
/usr/bin/open "$dir/report.html"
echo 'status: Local report opened'
