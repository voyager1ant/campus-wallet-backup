#!/usr/bin/env bash
# B5. Worker lease recovery: worker-1 claims a job and is stopped mid-job (no grace
#     period = crash). After LEASE_SECONDS the lease expires and worker-2 reclaims it.
. "$(dirname "$0")/common.sh"
OUT="$EV/05-lease-recovery.txt"; log_to "$OUT"
hr "B5 start $(ts)"
set_env WORKER_DELAY_SECONDS 10; set_env LEASE_SECONDS 15
say "Recreating both workers with WORKER_DELAY_SECONDS=10 LEASE_SECONDS=15"
docker compose up -d --force-recreate backup-worker-1 backup-worker-2
sleep 8
say "Pausing worker-2 so that worker-1 is the one that claims the new job"
docker compose stop backup-worker-2
printf 'Lease recovery evidence for %s at %s\n' "$RUN_ID" "$(ts)" > "$EV/lease-sample.txt"
curl -s -X POST "$API/files?owner_name=lease-test" -H "X-Admin-Token: $ADMIN_TOKEN" \
     -F "file=@$EV/lease-sample.txt" | tee "$EV/05-upload.json"; echo
FID=$(jf file_id < "$EV/05-upload.json"); save_state LEASE_FILE_ID "$FID"
Q="SELECT to_char(now(),'HH24:MI:SS') AS now, status, worker_id, attempts, to_char(lease_until,'HH24:MI:SS') AS lease_until FROM backup_jobs WHERE file_id='$FID';"
say "Waiting until the job is RUNNING with worker-1"
for i in $(seq 1 30); do
  row=$(ysqlq "SELECT status||' '||coalesce(worker_id,'-') FROM backup_jobs WHERE file_id='$FID';")
  echo "$(date +%H:%M:%S) $row"; [ "$row" = "RUNNING worker-1" ] && break; sleep 1
done
ysql "$Q"
say "CRASH: stopping backup-worker-1 with no grace period while it holds the lease"
docker compose stop -t 0 backup-worker-1
ysql "$Q"
say "Starting worker-2 (it may only claim the job after lease_until has passed)"
docker compose start backup-worker-2
for i in $(seq 1 40); do
  ysqlq "SELECT to_char(now(),'HH24:MI:SS')||'  '||status||'  '||coalesce(worker_id,'-')||'  attempts='||attempts||'  lease_until='||coalesce(to_char(lease_until,'HH24:MI:SS'),'-') FROM backup_jobs WHERE file_id='$FID';"
  st=$(ysqlq "SELECT status FROM backup_jobs WHERE file_id='$FID';"); [ "$st" = "VERIFIED" ] && break; sleep 2
done
hr "final job row"; ysql "SELECT job_id,status,worker_id,attempts,last_error FROM backup_jobs WHERE file_id='$FID';"
hr "catalogue"; curl -s "$API/files/$FID" | python3 -m json.tool
hr "worker-2 log"; docker compose logs --no-color --tail=40 backup-worker-2
hr "worker-1 log (last lines before the crash)"; docker compose logs --no-color --tail=15 backup-worker-1
FINAL=$(ysqlq "SELECT status||' by '||worker_id||', attempts='||attempts FROM backup_jobs WHERE file_id='$FID';")
say "Restoring normal settings (WORKER_DELAY_SECONDS=0) and restarting both workers"
set_env WORKER_DELAY_SECONDS 0
docker compose up -d --force-recreate backup-worker-1 backup-worker-2
summary "B5 lease: job for file $FID claimed by worker-1, worker-1 stopped mid-job, final state: $FINAL"
