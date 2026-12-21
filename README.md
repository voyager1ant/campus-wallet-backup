# Campus Wallet, Receipt Backup and Recovery

CSS4004 Distributed and Cloud Computing reference project.

This repository combines two assessments in one system:

- **Endterm pre-defense (40 points):** file upload, S3 catalogue metadata, SHA-256 verification, backup, simulated original loss, and restore.
- **Final project (100 points):** atomic campus-wallet transfers, double-entry ledger entries, deterministic JSON receipts, receipt backup, three YugabyteDB nodes, two backup workers, lease recovery, Raft failure experiments, and a full local Docker Compose deployment.

## Architecture

FastAPI writes wallet and catalogue data to YugabyteDB YSQL. Ordinary uploads and generated wallet receipts are stored in MinIO, a self-hosted S3-compatible object store running on your own machine, under `originals/`. Backup workers copy objects to `backups/`, download them again, and compare SHA-256 hashes before marking jobs `VERIFIED`. Restore copies a verified backup to `restored/` and verifies the restored bytes.

A wallet transaction and its pending receipt metadata commit together in YugabyteDB. Receipt generation and S3 upload happen afterward in a worker. The receipt key and JSON content are deterministic, so retries do not create another financial transaction. Do not claim that YugabyteDB and S3 commit atomically.

## Prerequisites

- Python 3.12
- Docker with Docker Compose
- AWS CLI (used as an S3-compatible client for your local MinIO)
- A local MinIO object store (one Docker container in the Compose file, no cloud account needed)
- At least 8 GB free RAM for the final three-node local cluster
- Git

## Local endterm setup

1. Copy `.env.example` to `.env`.
2. Replace `RUN_ID`, `ADMIN_TOKEN`, `S3_BUCKET`, and the MinIO credential placeholders. Never commit `.env`.
3. Start MinIO and create the bucket using the commands in the lab tutorial (A1).
4. Start one database node, the API, and one worker:

```bash
docker compose up -d yb1
until docker compose exec yb1 postgres/bin/pg_isready -U yugabyte -h yb1; do sleep 2; done
docker compose up --build -d api backup-worker-1
docker compose ps
curl http://localhost:8000/health
```

The health response must contain your own `RUN_ID`.

## Final cluster setup

Set the multi-host connection string in `.env`:

```text
DATABASE_URL=postgresql://yugabyte:yugabyte@yb1:5433,yb2:5433,yb3:5433/yugabyte?target_session_attrs=any
```

Then start the remaining database nodes and second worker:

```bash
docker compose --profile cluster up -d yb2 yb3
docker compose --profile cluster up -d --build api backup-worker-1 backup-worker-2
```

Check membership through `yb_servers()`. Inspect Raft leadership in the YugabyteDB tablet UI. Leadership is per tablet; there is not one global database leader.

## Main API routes

| Method | Route | Purpose |
|---|---|---|
| GET | `/health` | Check YugabyteDB, MinIO (S3), and `RUN_ID` |
| POST | `/accounts` | Create a wallet account |
| GET | `/accounts` | List accounts for the current run |
| POST | `/transfers` | Make an idempotent atomic transfer |
| GET | `/transfers/{transfer_id}` | Read a transfer and receipt metadata |
| GET | `/ledger/{transfer_id}` | Read its DEBIT and CREDIT entries |
| POST | `/files` | Upload an ordinary file |
| GET | `/files` | List catalogue records for the current run |
| GET | `/files/{file_id}` | Read file and backup-job status |
| GET | `/files/{file_id}/download/{copy_kind}` | Download `original`, `backup`, or `restored` |
| POST | `/files/{file_id}/restore` | Restore from a verified backup |

Mutating routes require `X-Admin-Token`. Transfers also require a unique `Idempotency-Key` containing 3–100 characters.

## Integration tests

Run tests only against your own environment and test `RUN_ID`:

```bash
docker compose exec api pytest -q tests/test_integration.py
```

For the short endterm defense, run only:

```bash
docker compose exec api pytest -q tests/test_integration.py::test_upload_backup_loss_and_restore
```

The recovery test deletes only the original object in MinIO. Never delete the backup during the loss exercise.

## Load test

Set `SENDER_ID` and `RECEIVER_ID` to funded accounts with enough balance for every request. Use small transfers and unique idempotency keys:

```bash
export API_URL=http://localhost:8000
export SENDER_ID='your-sender-uuid'
export RECEIVER_ID='your-receiver-uuid'
export REQUEST_COUNT=50
export CONCURRENCY=5
docker compose exec -e API_URL -e ADMIN_TOKEN -e SENDER_ID -e RECEIVER_ID \
-e REQUEST_COUNT -e CONCURRENCY \
api python scripts/load_transfers.py
```

Run load tests only against your own local deployment. Save raw output for the report.

## Evidence and submission

Keep these directories in your repository:

- `evidence/`: run manifest, raw test output, SQL results, checksum comparisons, deployment identifiers, and failure experiment records.
- `report/`: concise endterm summary or final report.
- `slides/`: five endterm slides or 10–12 final slides.

Every final screenshot and report must be traceable to the same `RUN_ID` and Git commit. Do not invent successful writes during quorum loss or copy performance values from another run.

## Deployment summary

Deploy the same Compose file from your final Git tag on your own machine with docker compose --profile cluster up -d --build and the settings from .env. The MinIO object store ships in the same Compose stack, so no extra services are needed; keep strong MinIO credentials in .env and never commit them. Everything stays local: the API listens on http://localhost:8000, MinIO on http://localhost:9000, and the database and workers communicate over the private Compose network.

Persistent Docker volumes are not backups. The three database containers on one host demonstrate container/process failure, not host-level high availability.

## Security and integrity rules

- Never commit credentials, tokens, private keys, or `.env`.
- Do not expose ports 5433, 7000, 9000, or 15433 publicly.
- Keep the stack local: do not forward or expose its ports beyond your own machine.
- Recover the cluster fully between destructive experiments.
- Record software versions and disclose AI assistance.
- You must understand and be able to modify every part of the submitted code.

The source is syntax-checked reference code. Each student must run their own integration, recovery, failure, and deployment tests and submit actual results.

## Final run: evidence scripts (B1–B9)

`scripts/final/` contains thin Bash wrappers around the exact commands of the lab
tutorial. Each one prints to the terminal **and** saves raw output into
`evidence/final/`, and appends one result line to `evidence/final/SUMMARY.md`.
They only orchestrate `curl`, `docker compose`, `ysqlsh`, `yb-admin` and the AWS CLI;
all application logic is in `app/`.

| Script | Step | Evidence file |
|---|---|---|
| `b1_cluster.sh [RUN_ID]` | 3-node RF3 cluster, worker-2, multi-host DATABASE_URL | `01-cluster.txt` |
| `b2_first_transfer.sh` | accounts, first transfer, ledger, receipt lifecycle | `02-first-transfer.txt` |
| `b3_idempotency_race.sh` | same key replay; 3 rounds of last-balance race | `03-idempotency-race.txt` |
| `b4_receipt.sh` | receipt original/backup hashes, content, regeneration | `04-receipt.txt` |
| `b5_lease.sh` | worker-1 crash mid-job, worker-2 reclaims after lease | `05-lease-recovery.txt` |
| `b6_raft.sh` | one node down, recovery, two nodes down, recovery | `06-raft-experiment.txt`, `06-probes.csv` |
| `b7_reconcile_tests.sh` | reconciliation SQL + full pytest suite | `07-reconcile-and-tests.txt` |
| `b8_redeploy.sh` | clean checkout of `final-release`, down/up, smoke tests | `08-deployment.txt` |
| `b9_load.sh` | 1/5/10 clients × 50 requests, CSV + SVG chart | `09-load*.txt/csv/svg` |
| `make_manifest.sh` | `evidence/run_manifest.txt` | |

## Changes made on top of the reference code

1. **Idempotent replay returns HTTP 200.** The reference handler returned the stored
   transfer from a route declared with `status_code=201`, so a replay also answered 201
   and `test_wallet_transfer_and_idempotency` (which expects 200) failed. Replays now
   return `JSONResponse(..., status_code=200)`.
2. **Retry on serialization conflicts.** Under YugabyteDB's snapshot isolation two
   concurrent transfers from the same account can end with SQLSTATE 40001 instead of
   waiting; the reference code turned that into HTTP 500. The transaction body moved to
   `transfer_once()` and the route retries it up to 5 times on 40001/40P01/55P03. A retry
   is safe because the failed transaction was fully rolled back and the Idempotency-Key
   prevents a second posting. After the retry the loser sees the new balance and gets 409.
3. **New test** `test_concurrent_last_balance_cannot_overdraw`: two different keys race
   for 80.00 out of 100.00; exactly one 201 and one 409, final balance 20.00.

## Known issue: new YugabyteDB volumes and file ownership

On the first run of B1, `yb2` and `yb3` restarted in a loop with
`PermissionError: [Errno 13] Permission denied: '/home/yugabyte/yb_data/conf'`
(`evidence/final/yb2-log.txt`): the new named volumes were owned by root, while the image runs as a
non-root user. Fix used in the final run (once, before `docker compose --profile cluster start yb2 yb3`):

```bash
IMG=yugabytedb/yugabyte:2026.1.3.2-b1
U=$(docker run --rm --entrypoint id $IMG -u); G=$(docker run --rm --entrypoint id $IMG -g)
for v in yb2-data yb3-data; do
  docker run --rm --user 0 --entrypoint chown -v campus-wallet-backup_$v:/d $IMG -R "$U:$G" /d
done
```
