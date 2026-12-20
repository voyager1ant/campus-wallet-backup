# Final run summary (CWFB-IVANOV-RUN01)
- [03:42:22] B1: cluster tservers ALIVE=1, RF="numReplicas":3, health={"status":"ok","run_id":"CWFB-LESBAY-FINAL01"}
- [03:50:10] B1: cluster tservers ALIVE=3, RF="numReplicas":3, health={"status":"ok","run_id":"CWFB-LESBAY-FINAL01"}
- [03:53:02] B2: transfer 84139fd6-3fc5-4bdb-ae06-04858d3fc1f6 HTTP 201; Alice 1000.00 -> 975.00, Bob 100.00 -> 125.00: OK (exactly 25.00 moved); ledger entries: 2 ['CREDIT', 'DEBIT']; transfer/receipt status: RECEIPT_READY BACKED_UP
- [03:58:00] B3 idempotency: repeat HTTP 200, same transfer_id=yes, balances unchanged=yes, ledger entries=2
- [03:58:02] B3 race: r1:[A=201,B=409,balance=20.00,posted=1] r2:[A=201,B=409,balance=20.00,posted=1] r3:[A=201,B=409,balance=20.00,posted=1] (expected one 201 + one 409, balance 20.00, posted 1)
- [04:00:18] B4: receipt original/backup/catalogue sha256 equal=yes (7f5b529250aef0e09140d25638358fd021df58428241c78bbff7122677096218); content run_id=CWFB-LESBAY-FINAL01 amount=25.00 ledger=['CREDIT', 'DEBIT'] -> OK; regenerated rebuilt=7f5b529250aef0e09140d25638358fd021df58428241c78bbff7122677096218 stored=7f5b529250aef0e09140d25638358fd021df58428241c78bbff7122677096218 identical=True
