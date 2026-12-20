#!/usr/bin/env bash
# B6. YugabyteDB / Raft failure experiment with real timestamps:
#   phase 1: one node (yb2) stopped during a transfer workload
#   phase 2: recovery of yb2
#   phase 3: two nodes (yb2+yb3) stopped -> RF3 majority lost, writes must fail honestly
#   phase 4: recovery of both, reconciliation (total balance must not change)
. "$(dirname "$0")/common.sh"
OUT="$EV/06-raft-experiment.txt"; log_to "$OUT"
PROBES="$EV/06-probes.csv"; [ -f "$PROBES" ] || echo "time,phase,i,http_code,seconds,idempotency_key" > "$PROBES"

leaders() {  # per-tablet Raft leaders of the wallet tables
  for t in accounts transfers ledger_entries; do
    echo "--- $t"; ybadmin list_tablets ysql.yugabyte "$t" 0 2>&1 | head -12
  done
}
replicas_of_first_accounts_tablet() {
  tab=$(ybadmin list_tablets ysql.yugabyte accounts 0 2>/dev/null | awk 'NR==2{print $1}')
  [ -n "$tab" ] && { echo "--- replicas of accounts tablet $tab"; ybadmin list_tablet_servers "$tab"; }
}
probe() {  # probe PHASE COUNT MAXTIME: sequential 1.00 transfers with timestamps
  for i in $(seq 1 "$2"); do
    k="$1-$RUN_ID-$i-$(date +%s)"
    r=$(curl -s -o "$TMP/probe" -w '%{http_code} %{time_total}' --max-time "$3" -X POST "$API/transfers" \
        -H "X-Admin-Token: $ADMIN_TOKEN" -H 'Content-Type: application/json' -H "Idempotency-Key: $k" \
        -d "$(transfer_json "$LOAD_SENDER" "$LOAD_RECEIVER" 1.00)")
    echo "$(date +%H:%M:%S),$1,$i,${r% *},${r#* },$k" | tee -a "$PROBES"
    sleep 1
  done
}
count_ok() { grep ",$1," "$PROBES" | awk -F, '$4==201' | wc -l | tr -d ' '; }
count_all() { grep ",$1," "$PROBES" | wc -l | tr -d ' '; }

hr "B6 start $(ts)"
if [ -z "${LOAD_SENDER:-}" ]; then
  save_state LOAD_SENDER "$(acct "LoadSender-$RUN_ID" 50000.00)"
  save_state LOAD_RECEIVER "$(acct "LoadReceiver-$RUN_ID" 0)"
fi
echo "LOAD_SENDER=$LOAD_SENDER LOAD_RECEIVER=$LOAD_RECEIVER"
hr "container IPs (to read Leader-IP columns)"; node_ips
TOTAL0=$(total_balance); TX0=$(ysqlq "SELECT count(*) FROM transfers WHERE run_id='$RUN_ID';")
echo "total balance before: $TOTAL0   transfers before: $TX0"
hr "BEFORE: tablet servers, masters, per-tablet leaders"
ybadmin list_all_tablet_servers; ybadmin list_all_masters; leaders; replicas_of_first_accounts_tablet

hr "PHASE 1: stop yb2 during a running workload"
say "starting background workload: 150 transfers, concurrency 5"
docker compose exec -T -e API_URL=http://localhost:8000 -e ADMIN_TOKEN -e SENDER_ID="$LOAD_SENDER" \
  -e RECEIVER_ID="$LOAD_RECEIVER" -e REQUEST_COUNT=150 -e CONCURRENCY=5 \
  api python scripts/load_transfers.py > "$EV/06-load-during-yb2-failure.txt" 2>&1 & LOADPID=$!
sleep 3
say "STOP yb2"; docker compose stop yb2
probe one-down 12 30
wait $LOADPID
say "workload finished:"; cat "$EV/06-load-during-yb2-failure.txt"
sleep 5
hr "AFTER yb2 stop: membership and leaders"
ybadmin list_all_tablet_servers; ybadmin list_all_masters
ysql "SELECT host,node_type FROM yb_servers() ORDER BY host;"
leaders; replicas_of_first_accounts_tablet
curl -s "$API/health"; echo

hr "PHASE 2: recover yb2"
say "START yb2"; docker compose start yb2
for i in $(seq 1 60); do a=$(alive_tservers); echo "ALIVE tservers: $a"; [ "$a" = "3" ] && break; sleep 5; done
say "yb2 back, ALIVE=$(alive_tservers)"; wait_health 120
sleep 20; leaders
TOTAL1=$(total_balance); echo "total balance after phase 2: $TOTAL1"

hr "PHASE 3: stop yb2 AND yb3 (majority of RF3 lost)"
TX2=$(ysqlq "SELECT count(*) FROM transfers WHERE run_id='$RUN_ID';")
say "STOP yb2 yb3"; docker compose stop yb2 yb3
probe two-down 6 12
say "health during quorum loss:"; curl -s -m 10 -w ' HTTP %{http_code}\n' "$API/health"
say "SQL on yb1 during quorum loss (8 s timeout):"; with_timeout 20 ysql "SELECT count(*) FROM accounts;" || true
with_timeout 20 ybadmin list_all_tablet_servers || true

hr "PHASE 4: recover yb2 and yb3"
say "START yb2 yb3"; docker compose start yb2 yb3
for i in $(seq 1 60); do a=$(with_timeout 15 alive_tservers); echo "ALIVE tservers: ${a:-?}"; [ "$a" = "3" ] && break; sleep 5; done
say "cluster back, ALIVE=$(alive_tservers)"; wait_health 180
probe recovered 3 30
sleep 20
hr "AFTER recovery: membership and leaders"
ybadmin list_all_tablet_servers; ybadmin list_all_masters; leaders
hr "Which of the quorum-loss requests were committed later? (ambiguous outcomes)"
ysql "SELECT idempotency_key, created_at FROM transfers WHERE run_id='$RUN_ID' AND idempotency_key LIKE 'two-down-%' ORDER BY created_at;"
LATE=$(ysqlq "SELECT count(*) FROM transfers WHERE run_id='$RUN_ID' AND idempotency_key LIKE 'two-down-%';")
TOTAL2=$(total_balance); TX3=$(ysqlq "SELECT count(*) FROM transfers WHERE run_id='$RUN_ID';")
echo "total balance: before=$TOTAL0 after-phase2=$TOTAL1 after-all=$TOTAL2"
echo "transfers: before phase3=$TX2 after recovery=$TX3"
hr "probe results (time,phase,i,http_code,seconds)"; cat "$PROBES"
LOADRES=$(tail -1 "$EV/06-load-during-yb2-failure.txt")
maxlat=$(grep ',one-down,' "$PROBES" | awk -F, 'BEGIN{m=0}{if($5>m)m=$5}END{print m}')
summary "B6 one node down (yb2): workload $LOADRES; probes 201=$(count_ok one-down)/$(count_all one-down), max probe latency ${maxlat}s"
summary "B6 two nodes down (yb2+yb3): probes 201=$(count_ok two-down)/$(count_all two-down) (codes: $(grep ',two-down,' "$PROBES" | cut -d, -f4 | sort | uniq -c | tr -s ' ' | tr '\n' ';')), later found committed in DB: $LATE"
summary "B6 recovery: probes 201=$(count_ok recovered)/$(count_all recovered); total balance before=$TOTAL0 after=$TOTAL2 (must be equal)"
