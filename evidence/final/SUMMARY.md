# Final run summary (CWFB-LESBAY-FINAL01)

Note: the first B1 line (ALIVE=1) is the failed first attempt: yb2/yb3 could not write to their new volumes (PermissionError, see yb2-log.txt). Fixed by chown of the volumes to the image user, then B1 was re-run (ALIVE=3).
- [03:42:22] B1: cluster tservers ALIVE=1, RF="numReplicas":3, health={"status":"ok","run_id":"CWFB-LESBAY-FINAL01"}
- [03:50:10] B1: cluster tservers ALIVE=3, RF="numReplicas":3, health={"status":"ok","run_id":"CWFB-LESBAY-FINAL01"}
- [03:53:02] B2: transfer 84139fd6-3fc5-4bdb-ae06-04858d3fc1f6 HTTP 201; Alice 1000.00 -> 975.00, Bob 100.00 -> 125.00: OK (exactly 25.00 moved); ledger entries: 2 ['CREDIT', 'DEBIT']; transfer/receipt status: RECEIPT_READY BACKED_UP
- [03:58:00] B3 idempotency: repeat HTTP 200, same transfer_id=yes, balances unchanged=yes, ledger entries=2
- [03:58:02] B3 race: r1:[A=201,B=409,balance=20.00,posted=1] r2:[A=201,B=409,balance=20.00,posted=1] r3:[A=201,B=409,balance=20.00,posted=1] (expected one 201 + one 409, balance 20.00, posted 1)
- [04:00:18] B4: receipt original/backup/catalogue sha256 equal=yes (7f5b529250aef0e09140d25638358fd021df58428241c78bbff7122677096218); content run_id=CWFB-LESBAY-FINAL01 amount=25.00 ledger=['CREDIT', 'DEBIT'] -> OK; regenerated rebuilt=7f5b529250aef0e09140d25638358fd021df58428241c78bbff7122677096218 stored=7f5b529250aef0e09140d25638358fd021df58428241c78bbff7122677096218 identical=True
- [04:03:41] B5 lease: job for file 48a6dd3e-61a7-47d4-9686-5fe7528cdf5a claimed by worker-1, worker-1 stopped mid-job, final state: VERIFIED by worker-2, attempts=2
- [04:09:58] B6 one node down (yb2): workload {'requests': 150, 'concurrency': 5, 'seconds': 22.1, 'requests_per_second': 6.79, 'median_ms': 221.38, 'p95_ms': 394.01, 'errors': 0}; probes 201=12/12, max probe latency 15.155687s
- [04:09:58] B6 two nodes down (yb2+yb3): probes 201=0/6 (codes:  2 000; 4 500;), later found committed in DB: 0
- [04:09:58] B6 recovery: probes 201=3/3; total balance before=51400.00 after=51400.00 (must be equal)
- [04:11:45] B7 reconciliation: unbalanced transfers=0, transfers without ledger=0, negative balances=0, ledger net=0.00
- [04:11:50] B7 tests: 7 passed in 5.35s
- [04:26:16] B8 redeploy from tag final-release (c641b99): data before=[14 accounts, 173 transfers, 346 ledger entries, 175 files, total balance 52560.00] after=[14 accounts, 173 transfers, 346 ledger entries, 175 files, total balance 52560.00] identical=yes; services running=7
- [04:26:21] B8 smoke: health={"status":"ok","run_id":"CWFB-LESBAY-FINAL01"}; transfer HTTP 201, receipt BACKED_UP; upload/delete/restore: RESTORE TEST PASSED
- [04:40:14] B9 load (50 req per level): {'requests': 50, 'concurrency': 1, 'seconds': 6.56, 'requests_per_second': 7.62, 'median_ms': 129.39, 'p95_ms': 147.85, 'errors': 0} {'requests': 50, 'concurrency': 5, 'seconds': 2.39, 'requests_per_second': 20.92, 'median_ms': 223.71, 'p95_ms': 307.23, 'errors': 0} {'requests': 50, 'concurrency': 10, 'seconds': 2.95, 'requests_per_second': 16.93, 'median_ms': 447.92, 'p95_ms': 1172.16, 'errors': 0} 
