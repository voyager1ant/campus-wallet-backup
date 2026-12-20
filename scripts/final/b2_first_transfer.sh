#!/usr/bin/env bash
# B2. Accounts + first atomic double-entry transfer + receipt lifecycle.
. "$(dirname "$0")/common.sh"
OUT="$EV/02-first-transfer.txt"; log_to "$OUT"
hr "B2 start $(ts)"
SENDER_ID=$(acct "Alice-$RUN_ID" 1000.00); RECEIVER_ID=$(acct "Bob-$RUN_ID" 100.00)
save_state SENDER_ID "$SENDER_ID"; save_state RECEIVER_ID "$RECEIVER_ID"
echo "SENDER_ID=$SENDER_ID"; echo "RECEIVER_ID=$RECEIVER_ID"
hr "balances BEFORE"; balances
A0=$(balance_of "$SENDER_ID"); B0=$(balance_of "$RECEIVER_ID")
PAYMENT_KEY="pay-$RUN_ID-001"; save_state PAYMENT_KEY "$PAYMENT_KEY"
hr "POST /transfers  Idempotency-Key: $PAYMENT_KEY  amount 25.00"
code=$(req POST /transfers "$(transfer_json "$SENDER_ID" "$RECEIVER_ID" 25.00)" "$PAYMENT_KEY" "$EV/02-transfer-response.json")
echo "HTTP $code"; python3 -m json.tool "$EV/02-transfer-response.json"
TRANSFER_ID=$(jf transfer_id < "$EV/02-transfer-response.json")
RECEIPT_FILE_ID=$(jf receipt.file_id < "$EV/02-transfer-response.json")
save_state TRANSFER_ID "$TRANSFER_ID"; save_state RECEIPT_FILE_ID "$RECEIPT_FILE_ID"
hr "receipt lifecycle (polling every second)"
last=""
for i in $(seq 1 60); do
  s=$(curl -s "$API/transfers/$TRANSFER_ID" | python3 -c 'import sys,json; d=json.load(sys.stdin); print("transfer="+d["status"], "receipt="+d["receipt"]["status"])')
  [ "$s" != "$last" ] && { say "$s"; last="$s"; }
  case "$s" in *RECEIPT_READY*BACKED_UP*) break;; esac; sleep 1
done
hr "balances AFTER"; balances
A1=$(balance_of "$SENDER_ID"); B1=$(balance_of "$RECEIVER_ID")
hr "GET /ledger/$TRANSFER_ID"; curl -s "$API/ledger/$TRANSFER_ID" | python3 -m json.tool | tee "$EV/02-ledger.json"
hr "GET /transfers/$TRANSFER_ID"; curl -s "$API/transfers/$TRANSFER_ID" | python3 -m json.tool
hr "SQL: one transfer row, two ledger rows, one receipt row (same transaction)"
ysql "SELECT transfer_id,idempotency_key,amount,status FROM transfers WHERE transfer_id='$TRANSFER_ID';"
ysql "SELECT direction,account_id,amount FROM ledger_entries WHERE transfer_id='$TRANSFER_ID' ORDER BY direction;"
ysql "SELECT file_id,file_kind,status,original_key,backup_key FROM files WHERE transfer_id='$TRANSFER_ID';"
. "$STATE"
python3 - "$A0" "$A1" "$B0" "$B1" "$code" <<'PY' > "$TMP/b2res"; cat "$TMP/b2res"
import sys
from decimal import Decimal as D
a0,a1,b0,b1,code = sys.argv[1:]
if code == "201":
    ok = D(a0)-D(a1) == D("25.00") and D(b1)-D(b0) == D("25.00")
    print(f"Alice {a0} -> {a1}, Bob {b0} -> {b1}: {'OK (exactly 25.00 moved)' if ok else 'MISMATCH'}")
else:
    print(f"HTTP {code}: transfer already existed (re-run), balances unchanged {a0}/{b0}")
PY
n=$(curl -s "$API/ledger/$TRANSFER_ID" | python3 -c 'import sys,json; e=json.load(sys.stdin); print(len(e), sorted(x["direction"] for x in e))')
st=$(curl -s "$API/transfers/$TRANSFER_ID" | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d["status"], d["receipt"]["status"])')
summary "B2: transfer $TRANSFER_ID HTTP $code; $(cat "$TMP/b2res"); ledger entries: $n; transfer/receipt status: $st"
