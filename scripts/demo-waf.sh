#!/usr/bin/env bash
# Scenario 2a: an SQL injection / XSS sent to the edge is blocked by ModSecurity (OWASP CRS).
source "$(dirname "$0")/lib.sh"

code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

log "Legitimate request"
c=$(code "$EDGE_URL/api/items?q=laptop"); echo "GET /api/items?q=laptop -> $c"
[[ $c == 200 ]] || fail "legitimate traffic should pass (got $c)"

log "SQL injection attempt"
c=$(code -G "$EDGE_URL/api/items" --data-urlencode "q=' OR 1=1 UNION SELECT username, password FROM pg_shadow--")
echo "GET /api/items?q=' OR 1=1 UNION SELECT ... -> $c"
[[ $c == 403 ]] || fail "SQL injection should be blocked by the WAF (got $c)"

log "Cross-site scripting attempt"
c=$(code -X POST "$EDGE_URL/api/items" -H 'Content-Type: application/json' -d '{"name":"<script>alert(document.cookie)</script>"}')
echo "POST /api/items {name: <script>...} -> $c"
[[ $c == 403 ]] || fail "XSS should be blocked by the WAF (got $c)"

ok "WAF blocks SQLi and XSS while letting legitimate traffic through"
