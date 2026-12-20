#!/usr/bin/env bash
# Writes evidence/run_manifest.txt (Part D1) from the saved final evidence.
. "$(dirname "$0")/common.sh"
STUDENT="${STUDENT:-Zhanbolat Lesbay / S23068041}"
REPO="$(git remote get-url origin 2>/dev/null)"
line() { grep "$1" "$SUMMARY" | tail -1 | sed 's/^- \[[0-9:]*\] //'; }
first_time=$(head -1 "$EV/timeline.txt" | cut -c2-26); last_time=$(tail -1 "$EV/timeline.txt" | cut -c2-26)
cat > evidence/run_manifest.txt <<M
Student name / student ID: $STUDENT
RUN_ID: $RUN_ID   (endterm pre-defense run: ${ENDTERM_RUN_ID:-$RUN_ID})
Git repository: $REPO
Final commit hash: $(git rev-parse HEAD)
Final-release tag: $(git rev-parse --short "final-release^{commit}" 2>/dev/null || echo not-yet-tagged)
Endterm tag: endterm-pre-defense ($(git rev-parse --short "endterm-pre-defense^{commit}" 2>/dev/null))
Host machine (OS, CPU, RAM): macOS $(sw_vers -productVersion 2>/dev/null), $(sysctl -n machdep.cpu.brand_string 2>/dev/null), $(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824 )) GB
Docker / Docker Compose version: $(docker version --format '{{.Server.Version}}') / $(docker compose version --short)
YugabyteDB image: $(grep -m1 'yugabytedb/yugabyte' docker-compose.yml | awk '{print $2}')  (3 nodes, RF3)
MinIO endpoint (local run): http://localhost:9000
S3 bucket name: $(echo "$S3_BUCKET" | sed -E 's/^(.{4}).*(.{4})$/\1****\2/')
Test start/end time with timezone: $first_time  ->  $last_time
Integration test result: $(line 'B7 tests')
Worker-recovery test result: $(line 'B5 lease')
DB-node failure test result: $(line 'B6 one node'); $(line 'B6 two nodes'); $(line 'B6 recovery')
Load-test result summary: see evidence/final/09-load.csv - $(tr '\n' ' ' < "$EV/09-load-raw.txt" 2>/dev/null)
Known limitations: three DB containers on one Docker host (no host-level fault tolerance); originals and backups on the same MinIO server and host; DB commit and S3 upload are not atomic (receipt generated after commit by a worker, retried deterministically); persistent volumes are not backups; load generated on the same machine as the system under test.

Local deployment record (B8):
Docker Compose project name: $(basename "$ROOT" | tr '[:upper:]' '[:lower:]')
Deployment smoke-test results (health, transfer, restore): $(line 'B8 smoke')
Redeploy result (data survived the restart): $(line 'B8 redeploy')
M
cat evidence/run_manifest.txt
