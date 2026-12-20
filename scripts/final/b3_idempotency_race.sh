#!/usr/bin/env bash
# B3. Same Idempotency-Key -> same transfer; two different keys racing for the
#     last 100 credits -> exactly one 80.00 transfer, balance 20.00 (never negative).
. "$(dirname "$0")/common.sh"
OUT="$EV/03-idempotency-race.txt"; log_to "$OUT"
ROUNDS="${ROUNDS:-3}"
hr "B3 start $(ts)"
hr "Part 1: repeat the first transfer with the SAME key $PAYMENT_KEY"
A0=$(balance_of "$SENDER_ID"); B0=$(balance_of "$RECEIVER_ID")
code=$(req POST /transfers "$(transfer_json "$SENDER_ID" "$RECEIVER_ID" 25.00)" "$PAYMENT_KEY" "$EV/03-repeat-response.json")
echo "HTTP $code"; python3 -m json.tool "$EV/03-repeat-response.json"
RID=$(jf transfer_id < "$EV/03-repeat-response.json")
A1=$(balance_of "$SENDER_ID"); B1=$(balance_of "$RECEIVER_ID")
echo "original transfer_id: $TRANSFER_ID"; echo "repeat   transfer_id: $RID"
echo "Alice $A0 -> $A1   Bob $B0 -> $B1"
ysql "SELECT count(*) AS transfers_with_this_key FROM transfers WHERE run_id='$RUN_ID' AND idempotency_key='$PAYMENT_KEY';"
ysql "SELECT count(*) AS ledger_entries FROM ledger_entries WHERE transfer_id='$TRANSFER_ID';"
same=no; [ "$RID" = "$TRANSFER_ID" ] && same=yes
unch=no; [ "$A0" = "$A1" ] && [ "$B0" = "$B1" ] && unch=yes
summary "B3 idempotency: repeat HTTP $code, same transfer_id=$same, balances unchanged=$unch, ledger entries=$(ysqlq "SELECT count(*) FROM ledger_entries WHERE transfer_id='$TRANSFER_ID';")"

hr "Part 2: last-balance race ($ROUNDS rounds, 2 concurrent requests of 80.00 from 100.00)"
R1=$(acct "Receiver1-$RUN_ID" 0); R2=$(acct "Receiver2-$RUN_ID" 0)
results=""
for r in $(seq 1 "$ROUNDS"); do
  POOR=$(acct "Poor-$RUN_ID-r$r-$(date +%s)" 100.00)
  echo; echo "--- round $r: poor account $POOR (100.00)"
  KA="race-A-$RUN_ID-r$r-$(date +%s)"; KB="race-B-$RUN_ID-r$r-$(date +%s)"
  say "firing both requests now"
  req POST /transfers "$(transfer_json "$POOR" "$R1" 80.00)" "$KA" "$TMP/raceA" > "$TMP/codeA" & pa=$!
  req POST /transfers "$(transfer_json "$POOR" "$R2" 80.00)" "$KB" "$TMP/raceB" > "$TMP/codeB" & pb=$!
  wait $pa $pb
  ca=$(cat "$TMP/codeA"); cb=$(cat "$TMP/codeB")
  echo "request A ($KA): HTTP $ca  $(head -c 160 "$TMP/raceA")"
  echo "request B ($KB): HTTP $cb  $(head -c 160 "$TMP/raceB")"
  bal=$(balance_of "$POOR")
  posted=$(ysqlq "SELECT count(*) FROM transfers WHERE from_account='$POOR';")
  echo "final poor balance: $bal   transfers posted from poor: $posted"
  results="$results r$r:[A=$ca,B=$cb,balance=$bal,posted=$posted]"
done
summary "B3 race:$results (expected one 201 + one 409, balance 20.00, posted 1)"
