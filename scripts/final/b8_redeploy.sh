#!/usr/bin/env bash
# B8. Deploy the full stack from a clean checkout of the final-release tag, prove that
#     data in the named volumes survives `down` + `up`, then smoke-test the deployment.
. "$(dirname "$0")/common.sh"
OUT="$EV/08-deployment.txt"; log_to "$OUT"
TAG="${TAG:-final-release}"; PROJECT="$(basename "$ROOT" | tr '[:upper:]' '[:lower:]')"
CLONE="$HOME/cw-release-deploy"
hr "B8 start $(ts)"
git rev-parse --verify -q "$TAG" >/dev/null || { echo "Tag $TAG not found. Commit, then: git tag -a $TAG -m 'Final release'"; exit 1; }
echo "tag $TAG -> $(git rev-parse "$TAG^{commit}")"; echo "compose project: $PROJECT"
count_all() { ysqlq "SELECT (SELECT count(*) FROM accounts WHERE run_id='$RUN_ID')||' accounts, '||
 (SELECT count(*) FROM transfers WHERE run_id='$RUN_ID')||' transfers, '||
 (SELECT count(*) FROM ledger_entries)||' ledger entries, '||
 (SELECT count(*) FROM files WHERE run_id='$RUN_ID')||' files, total balance '||
 (SELECT sum(balance) FROM accounts WHERE run_id='$RUN_ID');"; }
BEFORE=$(count_all); echo "BEFORE: $BEFORE"
hr "clean checkout of $TAG"
[ -d "$CLONE" ] && mv "$CLONE" "$CLONE.old.$(date +%s)"
git clone -q "$ROOT" "$CLONE" && (cd "$CLONE" && git checkout -q "$TAG" && git log -1 --oneline)
cp .env "$CLONE/.env"
hr "docker compose down (containers removed, named volumes kept - no -v!)"
docker compose -p "$PROJECT" down
docker volume ls | grep -E "$PROJECT"
hr "docker compose --profile cluster up -d --build (from the tag checkout)"
(cd "$CLONE" && docker compose -p "$PROJECT" --profile cluster up -d --build)
wait_health 300
for i in $(seq 1 60); do a=$(alive_tservers); echo "ALIVE tservers: $a"; [ "$a" = "3" ] && break; sleep 5; done
docker compose -p "$PROJECT" ps
AFTER=$(count_all); echo "AFTER:  $AFTER"
same=no; [ "$BEFORE" = "$AFTER" ] && same=yes
summary "B8 redeploy from tag $TAG ($(git rev-parse --short "$TAG^{commit}")): data before=[$BEFORE] after=[$AFTER] identical=$same; services running=$(docker compose -p "$PROJECT" ps --status running -q | wc -l | tr -d ' ')"

hr "SMOKE 1: health"; H=$(curl -s "$API/health"); echo "$H"
hr "SMOKE 2: transfer + receipt backup"
K="smoke-$RUN_ID-$(date +%s)"
code=$(req POST /transfers "$(transfer_json "$SENDER_ID" "$RECEIVER_ID" 1.00)" "$K" "$EV/08-smoke-transfer.json")
echo "HTTP $code"; python3 -m json.tool "$EV/08-smoke-transfer.json"
SF=$(jf receipt.file_id < "$EV/08-smoke-transfer.json"); wait_backed_up "$SF" 60; RS=$(curl -s "$API/files/$SF" | jf file.status)
hr "SMOKE 3: upload -> verified backup -> delete original -> restore"
printf 'Deployment smoke test for %s at %s\n' "$RUN_ID" "$(ts)" > "$EV/smoke-sample.txt"
curl -s -X POST "$API/files?owner_name=smoke" -H "X-Admin-Token: $ADMIN_TOKEN" -F "file=@$EV/smoke-sample.txt" > "$EV/08-smoke-upload.json"
cat "$EV/08-smoke-upload.json"; echo
F=$(jf file_id < "$EV/08-smoke-upload.json"); wait_backed_up "$F" 60
KEY="originals/$RUN_ID/$F/smoke-sample.txt"
docker compose exec -T api python scripts/simulate_loss.py "$KEY"
aws s3api head-object --bucket "$S3_BUCKET" --key "$KEY" --endpoint-url "$S3EP" 2>&1 | tail -1
curl -s -X POST "$API/files/$F/restore" -H "X-Admin-Token: $ADMIN_TOKEN"; echo
curl -s -L "$API/files/$F/download/restored" -o "$EV/smoke-restored.txt"
shasum -a 256 "$EV/smoke-sample.txt" "$EV/smoke-restored.txt"
RT=FAILED; cmp "$EV/smoke-sample.txt" "$EV/smoke-restored.txt" && RT="RESTORE TEST PASSED"; echo "$RT"
hr "log excerpts"
for s in api backup-worker-1 backup-worker-2; do echo "--- $s"; docker compose -p "$PROJECT" logs --no-color --tail=8 $s; done
summary "B8 smoke: health=$H; transfer HTTP $code, receipt $RS; upload/delete/restore: $RT"
