#!/usr/bin/env bash
# B4. Receipt JSON: catalogue, original vs backup hashes, content, determinism.
. "$(dirname "$0")/common.sh"
OUT="$EV/04-receipt.txt"; log_to "$OUT"
hr "B4 start $(ts)  transfer=$TRANSFER_ID receipt_file=$RECEIPT_FILE_ID"
hr "catalogue"; curl -s "$API/files/$RECEIPT_FILE_ID" | python3 -m json.tool | tee "$EV/04-receipt-catalogue.json"
CAT=$(jf file.sha256 < "$EV/04-receipt-catalogue.json")
curl -s -L "$API/files/$RECEIPT_FILE_ID/download/original" -o "$EV/receipt-original.json"
curl -s -L "$API/files/$RECEIPT_FILE_ID/download/backup"   -o "$EV/receipt-backup.json"
hr "sha256"; echo "catalogue: $CAT"
shasum -a 256 "$EV/receipt-original.json" "$EV/receipt-backup.json"
O=$(shasum -a 256 "$EV/receipt-original.json" | cut -d' ' -f1); B=$(shasum -a 256 "$EV/receipt-backup.json" | cut -d' ' -f1)
match=no; [ "$O" = "$B" ] && [ "$O" = "$CAT" ] && match=yes; echo "all three equal: $match"
hr "receipt content"; cat "$EV/receipt-original.json"; echo
content=$(python3 - "$EV/receipt-original.json" "$RUN_ID" "$TRANSFER_ID" <<'PY'
import sys, json
r = json.load(open(sys.argv[1]))
dirs = sorted(e["direction"] for e in r["ledger"])
ok = r["run_id"] == sys.argv[2] and r["transfer_id"] == sys.argv[3] and dirs == ["CREDIT", "DEBIT"] \
     and all(e["amount"] == r["amount"] for e in r["ledger"])
print(f"run_id={r['run_id']} amount={r['amount']} ledger={dirs} -> {'OK' if ok else 'CHECK'}")
PY
); echo "$content"
hr "objects in MinIO (AWS CLI, S3 API)"
aws s3 ls "s3://$S3_BUCKET/originals/$RUN_ID/receipts/$TRANSFER_ID.json" --endpoint-url "$S3EP"
aws s3 ls "s3://$S3_BUCKET/backups/$RUN_ID/$RECEIPT_FILE_ID/" --recursive --endpoint-url "$S3EP"
hr "determinism: rebuild the receipt from the database and hash it again"
det=$(docker compose exec -T api python - "$TRANSFER_ID" <<'PY'
import sys, json, hashlib
from app.db import connect, money
tid = sys.argv[1]
with connect() as conn, conn.cursor() as cur:
    cur.execute("SELECT * FROM transfers WHERE transfer_id=%s", (tid,)); t = cur.fetchone()
    cur.execute("SELECT account_id,direction,amount FROM ledger_entries WHERE transfer_id=%s ORDER BY direction", (tid,))
    entries = [{"account_id": str(e["account_id"]), "direction": e["direction"], "amount": money(e["amount"])} for e in cur.fetchall()]
    cur.execute("SELECT sha256 FROM files WHERE transfer_id=%s", (tid,)); stored = cur.fetchone()["sha256"]
receipt = {"run_id": t["run_id"], "transfer_id": str(t["transfer_id"]), "from_account": str(t["from_account"]),
           "to_account": str(t["to_account"]), "amount": money(t["amount"]), "ledger": entries}
digest = hashlib.sha256(json.dumps(receipt, sort_keys=True, indent=2).encode()).hexdigest()
print(f"rebuilt={digest} stored={stored} identical={digest == stored}")
PY
); echo "$det"
summary "B4: receipt original/backup/catalogue sha256 equal=$match ($O); content $content; regenerated $det"
