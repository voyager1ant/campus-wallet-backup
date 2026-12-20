#!/usr/bin/env bash
# B7. Reconciliation (value is conserved, every transfer = 1 DEBIT + 1 CREDIT) and
#     the full integration suite inside the API container.
. "$(dirname "$0")/common.sh"
OUT="$EV/07-reconcile-and-tests.txt"; log_to "$OUT"
hr "B7 start $(ts)"
hr "total balance per run"
ysql "SELECT run_id,count(*) AS accounts,sum(balance) AS total_balance FROM accounts GROUP BY run_id ORDER BY run_id;"
hr "negative balances (must be 0)"
NEG=$(ysqlq "SELECT count(*) FROM accounts WHERE balance < 0;"); echo "$NEG"
hr "transfers that are NOT exactly one DEBIT + one CREDIT of equal amount (must return 0 rows)"
ysql "SELECT t.transfer_id,count(*) AS entries,
  count(*) FILTER (WHERE l.direction='DEBIT') AS debits,
  count(*) FILTER (WHERE l.direction='CREDIT') AS credits,
  sum(CASE WHEN l.direction='DEBIT' THEN l.amount ELSE -l.amount END) AS net
FROM transfers t JOIN ledger_entries l USING(transfer_id)
GROUP BY t.transfer_id
HAVING count(*)<>2
  OR count(*) FILTER (WHERE l.direction='DEBIT')<>1
  OR count(*) FILTER (WHERE l.direction='CREDIT')<>1
  OR sum(CASE WHEN l.direction='DEBIT' THEN l.amount ELSE -l.amount END)<>0;"
BAD=$(ysqlq "SELECT count(*) FROM (SELECT t.transfer_id FROM transfers t JOIN ledger_entries l USING(transfer_id)
GROUP BY t.transfer_id HAVING count(*)<>2 OR count(*) FILTER (WHERE l.direction='DEBIT')<>1
OR count(*) FILTER (WHERE l.direction='CREDIT')<>1
OR sum(CASE WHEN l.direction='DEBIT' THEN l.amount ELSE -l.amount END)<>0) x;")
ORPH=$(ysqlq "SELECT count(*) FROM transfers t WHERE NOT EXISTS (SELECT 1 FROM ledger_entries l WHERE l.transfer_id=t.transfer_id);")
hr "ledger vs balances: sum(CREDIT)-sum(DEBIT) over all ledger entries (must be 0)"
NET=$(ysqlq "SELECT coalesce(sum(CASE WHEN direction='CREDIT' THEN amount ELSE -amount END),0) FROM ledger_entries;"); echo "$NET"
hr "receipts and backup jobs by status"
ysql "SELECT t.status AS transfer_status, f.status AS receipt_status, count(*) FROM transfers t LEFT JOIN files f USING(transfer_id) WHERE t.run_id='$RUN_ID' GROUP BY 1,2 ORDER BY 1,2;"
ysql "SELECT status, count(*) FROM backup_jobs GROUP BY status ORDER BY status;"
summary "B7 reconciliation: unbalanced transfers=$BAD, transfers without ledger=$ORPH, negative balances=$NEG, ledger net=$NET"
hr "integration suite"
docker compose exec -T api pytest -q -rA -p no:warnings tests/test_integration.py | tee "$EV/07-pytest-final.txt"
summary "B7 tests: $(tail -1 "$EV/07-pytest-final.txt")"
