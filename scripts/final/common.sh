#!/usr/bin/env bash
# Shared helpers for the Part B evidence scripts (macOS bash 3.2 compatible).
# Every script saves raw output into evidence/final/ and appends one line per
# result to evidence/final/SUMMARY.md, so the report numbers come from real runs.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
[ -f .env ] || { echo "No .env in $ROOT"; exit 1; }
set -a; . ./.env; set +a
export COMPOSE_PROFILES=cluster
API="${API:-http://localhost:8000}"
S3EP="${S3_ENDPOINT_URL:-http://localhost:9000}"
EV="$ROOT/evidence/final"; TMP="$EV/.tmp"; mkdir -p "$EV" "$TMP"
STATE="$EV/state.env"; touch "$STATE"; . "$STATE"
SUMMARY="$EV/SUMMARY.md"; [ -f "$SUMMARY" ] || echo "# Final run summary ($RUN_ID)" > "$SUMMARY"

ts()      { date '+%Y-%m-%d %H:%M:%S %z'; }
say()     { echo "[$(ts)] $*" | tee -a "$EV/timeline.txt"; }
hr()      { echo; echo "================ $* ================"; }
summary() { echo "- [$(date '+%H:%M:%S')] $*" >> "$SUMMARY"; echo ">> SUMMARY: $*"; }
save_state() {  # save_state KEY VALUE  (remembered between scripts)
  grep -v "^$1=" "$STATE" > "$STATE.tmp" 2>/dev/null; echo "$1=$2" >> "$STATE.tmp"
  mv "$STATE.tmp" "$STATE"; eval "export $1=\"\$2\""; }
set_env() {     # set_env KEY VALUE  (edits .env safely)
  python3 - "$1" "$2" <<'PY'
import sys
k, v = sys.argv[1], sys.argv[2]
lines = open(".env").read().splitlines()
out, done = [], False
for l in lines:
    if l.startswith(k + "="):
        out.append(f"{k}={v}"); done = True
    else:
        out.append(l)
if not done:
    out.append(f"{k}={v}")
open(".env", "w").write("\n".join(out) + "\n")
PY
  eval "export $1=\"\$2\""; }

# JSON field from stdin:  jf transfer_id   /  jf receipt.file_id
jf() { python3 -c '
import sys, json
d = json.load(sys.stdin)
for k in sys.argv[1].split("."):
    d = d[int(k)] if k.isdigit() else d[k]
print("" if d is None else d)' "$1"; }

# req METHOD PATH [JSON] [IDEMPOTENCY_KEY] [BODY_FILE]  -> prints HTTP code, body saved to file
req() {
  local m="$1" p="$2" d="${3:-}" k="${4:-}" out="${5:-$TMP/body}"
  local args=(-s -o "$out" -w '%{http_code}' --max-time "${MAXT:-30}" -X "$m" "$API$p" -H "X-Admin-Token: $ADMIN_TOKEN")
  [ -n "$d" ] && args+=(-H 'Content-Type: application/json' -d "$d")
  [ -n "$k" ] && args+=(-H "Idempotency-Key: $k")
  curl "${args[@]}"
}
transfer_json() { echo "{\"from_account\":\"$1\",\"to_account\":\"$2\",\"amount\":\"$3\"}"; }

# acct NAME BALANCE -> account_id (creates it, or finds the existing one on re-runs)
acct() {
  local code; code=$(req POST /accounts "{\"owner_name\":\"$1\",\"initial_balance\":\"$2\"}" "" "$TMP/acct")
  if [ "$code" = "201" ]; then jf account_id < "$TMP/acct"; return; fi
  curl -s "$API/accounts" | python3 -c '
import sys, json
n = sys.argv[1]
print(next(a["account_id"] for a in json.load(sys.stdin) if a["owner_name"] == n))' "$1"
}
balances() { curl -s "$API/accounts" | python3 -c '
import sys, json
for a in json.load(sys.stdin): print("%-45s %12s  %s" % (a["owner_name"], a["balance"], a["account_id"]))'; }
balance_of() { curl -s "$API/accounts" | python3 -c '
import sys, json
print(next(a["balance"] for a in json.load(sys.stdin) if a["account_id"] == sys.argv[1]))' "$1"; }

# SQL through yb1 (8 s statement timeout so a lost quorum cannot hang the script)
ysql()  { docker compose exec -T -e PGOPTIONS='-c statement_timeout=8000' yb1 bin/ysqlsh -h yb1 -U yugabyte -d yugabyte -c "$1"; }
ysqlq() { docker compose exec -T -e PGOPTIONS='-c statement_timeout=8000' yb1 bin/ysqlsh -h yb1 -U yugabyte -d yugabyte -At -c "$1"; }
ybadmin() { docker compose exec -T yb1 bin/yb-admin --master_addresses yb1:7100 --timeout_ms 8000 "$@"; }
alive_tservers() { ybadmin list_all_tablet_servers 2>/dev/null | grep -c ALIVE; }
node_ips() { for n in yb1 yb2 yb3; do
  id=$(docker compose ps -aq $n 2>/dev/null); [ -n "$id" ] && echo "$n $(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' $id)"; done; }
total_balance() { ysqlq "SELECT sum(balance) FROM accounts WHERE run_id='$RUN_ID';"; }

wait_health() {  # wait_health SECONDS
  local i=0 lim="${1:-180}"
  while [ $i -lt "$lim" ]; do
    if [ "$(curl -s -o "$TMP/health" -w '%{http_code}' --max-time 5 "$API/health")" = "200" ]; then
      cat "$TMP/health"; echo; return 0; fi
    sleep 3; i=$((i+3))
  done
  echo "health not OK after ${lim}s"; return 1
}
# wait until a file reaches BACKED_UP; prints every status change
wait_backed_up() {  # wait_backed_up FILE_ID SECONDS
  local last="" i=0
  while [ $i -lt "${2:-60}" ]; do
    s=$(curl -s "$API/files/$1" | python3 -c 'import sys,json; d=json.load(sys.stdin); j=d.get("backup_job") or {}; print(d["file"]["status"], j.get("status"), j.get("worker_id"), j.get("attempts"))' 2>/dev/null)
    [ "$s" != "$last" ] && { say "file $1 -> $s"; last="$s"; }
    case "$s" in BACKED_UP*|RESTORED*) return 0;; esac
    sleep 1; i=$((i+1))
  done
  return 1
}
# send everything this script prints to the terminal AND to an evidence file
log_to() { : > "$1"; exec > >(tee -a "$1") 2>&1; }
# with_timeout SECONDS command...   (macOS has no `timeout` command)
with_timeout() {
  local s="$1"; shift
  "$@" & local p=$!
  ( sleep "$s"; kill "$p" 2>/dev/null && echo "(stopped after ${s}s: no answer)" ) >&2 & local k=$!
  wait "$p" 2>/dev/null; local rc=$?
  kill "$k" 2>/dev/null; return $rc
}
