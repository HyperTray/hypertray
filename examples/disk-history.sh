#!/bin/bash
# Keep the latest five samples next to this script. Use a private writable folder.
set -eo pipefail
umask 077
log="$(dirname "$0")/disk-history.tsv"
tmp=$(mktemp "$log.XXXXXX")
trap 'rm -f "$tmp"' EXIT
free=$(df -g / | awk 'NR == 2 { print $4 }')
[[ $free =~ ^[0-9]+$ ]]
printf '%s\t%s\n' "$(date -u +%FT%TZ)" "$free" > "$tmp"
if [[ -f "$log" ]]; then head -n 4 "$log" >> "$tmp"; fi
mv "$tmp" "$log"

printf '{"text":"%s GiB","menu":{"text":"Free disk space","items":[' "$free"
separator=''
while read -r stamp gib; do
    [[ $stamp =~ ^[0-9T:Z-]+$ && $gib =~ ^[0-9]+$ ]] || continue
    printf '%s{"title":"%s GiB free","icon":"hard-drive","timestamp":"%s"}' "$separator" "$gib" "$stamp"
    separator=','
done < "$log"
printf ']}}\n'
