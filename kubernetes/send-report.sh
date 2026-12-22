#!/bin/bash
# Runs jota-cert-checker.sh and, if MAIL_TO is set, emails the HTML report.
# Exits non-zero if the email cannot be sent (the script's own -m option
# exits 0 in that case, which would hide the failure).
set -euo pipefail

sites_file="${SITES_FILE:-/config/sitelist}"
sites=$(mktemp)

# Allow comments, blank lines, CRLF and hosts without a port (443 assumed)
tr -d '\r' < "$sites_file" \
  | sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' -e '/:/!s/$/:443/' > "$sites"
[ -s "$sites" ] || { echo "No sites found in $sites_file" >&2; exit 1; }

if [ -z "${MAIL_TO:-}" ]; then
  exec /home/jota/jota-cert-checker.sh -f "$sites" -o terminal
fi

/home/jota/jota-cert-checker.sh -f "$sites" -o terminal -o html
sed -i '/forkme/d' "$html_file"
mutt -e 'set content_type="text/html"' -e 'set copy=no' \
  -s "${MAIL_SUBJECT:-SSL certs expiration check}" "$MAIL_TO" < "$html_file"
echo "Report sent to $MAIL_TO"
