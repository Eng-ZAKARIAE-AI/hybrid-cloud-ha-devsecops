#!/usr/bin/env bash
# Scenario 2a: an SQL injection / XSS sent to the edge is blocked by ModSecurity (OWASP CRS).
# Load the shared environment and helper functions.
source "$(dirname "$0")/lib.sh"

# Return only the HTTP status code for a curl request.
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

# Announce and issue a normal API request through the WAF.
log "Legitimate request"
# Capture the returned status and display it.
c=$(code "$EDGE_URL/api/items?q=laptop"); echo "GET /api/items?q=laptop -> $c"
# Require normal traffic to reach the application successfully.
[[ $c == 200 ]] || fail "legitimate traffic should pass (got $c)"

# Announce the SQL injection test.
log "SQL injection attempt"
# URL-encode the suspicious query string before sending it to the API.
c=$(code -G "$EDGE_URL/api/items" --data-urlencode "q=' OR 1=1 UNION SELECT username, password FROM pg_shadow--")
# Display the observed status without printing the full payload.
echo "GET /api/items?q=' OR 1=1 UNION SELECT ... -> $c"
# Require the WAF to reject the suspicious request.
[[ $c == 403 ]] || fail "SQL injection should be blocked by the WAF (got $c)"

# Announce the cross-site scripting payload test.
log "Cross-site scripting attempt"
# Submit a JSON item name containing a script tag.
c=$(code -X POST "$EDGE_URL/api/items" -H 'Content-Type: application/json' -d '{"name":"<script>alert(document.cookie)</script>"}')
# Display the response status.
echo "POST /api/items {name: <script>...} -> $c"
# Require the WAF to reject the payload.
[[ $c == 403 ]] || fail "XSS should be blocked by the WAF (got $c)"

# Report success only after both malicious requests were blocked.
ok "WAF blocks SQLi and XSS while letting legitimate traffic through"
