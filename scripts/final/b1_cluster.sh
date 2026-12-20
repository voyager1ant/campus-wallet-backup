#!/usr/bin/env bash
# B1. Grow YugabyteDB from one node to a three-node RF3 cluster, start worker-2.
# Usage: ./scripts/final/b1_cluster.sh [NEW_RUN_ID]     e.g. CWFB-LESBAY-FINAL01
. "$(dirname "$0")/common.sh"
OUT="$EV/01-cluster.txt"; log_to "$OUT"
hr "B1 start $(ts)"
if [ -n "${1:-}" ]; then
  say "Setting RUN_ID=$1 (endterm run used $RUN_ID)"
  save_state ENDTERM_RUN_ID "$RUN_ID"; set_env RUN_ID "$1"
fi
set_env DATABASE_URL 'postgresql://yugabyte:yugabyte@yb1:5433,yb2:5433,yb3:5433/yugabyte?target_session_attrs=any'
set_env WORKER_DELAY_SECONDS 0
echo "RUN_ID=$RUN_ID"; echo "DATABASE_URL=$DATABASE_URL"
mem=$(docker info --format '{{.MemTotal}}'); echo "Docker memory: $((mem/1024/1024)) MiB"
[ "$mem" -lt 7000000000 ] && echo "WARNING: give Docker Desktop at least 8 GB (Settings > Resources > Memory)"

say "Starting yb2 and yb3"
docker compose up -d yb2 yb3
for i in $(seq 1 60); do
  n=$(ysqlq "SELECT count(*) FROM yb_servers();" 2>/dev/null | tr -d '[:space:]')
  echo "yb_servers count = ${n:-?}"; [ "$n" = "3" ] && break; sleep 5
done
hr "yb_servers()"
ysql "SELECT host,port,node_type,cloud,region,zone FROM yb_servers() ORDER BY host;"
hr "replication factor"
ybadmin get_universe_config | tr ',' '\n' | grep -i numReplicas || true
if ! ybadmin get_universe_config | grep -q '"numReplicas":3'; then
  pl=$(ysqlq "SELECT cloud||'.'||region||'.'||zone FROM yb_servers() LIMIT 1;" | tr -d '[:space:]')
  say "RF is not 3 yet -> modify_placement_info $pl 3"
  ybadmin modify_placement_info "$pl" 3
  ybadmin get_universe_config | tr ',' '\n' | grep -i numReplicas
fi
say "Waiting for the load balancer to finish re-replicating tablets"
for i in $(seq 1 60); do
  p=$(ybadmin get_load_move_completion 2>/dev/null | grep -o '[0-9.]*' | head -1)
  echo "load move completion: ${p:-?}%"; case "$p" in 100*) break;; esac; sleep 5
done
hr "yugabyted status (yb1)"
docker compose exec -T yb1 bin/yugabyted status --base_dir=/home/yugabyte/yb_data
hr "masters and tablet servers"
ybadmin list_all_masters; ybadmin list_all_tablet_servers
hr "container IPs"; node_ips

say "Recreating api + both workers with the multi-host DATABASE_URL"
docker compose up -d --build api backup-worker-1 backup-worker-2
wait_health 180
docker compose ps
H=$(curl -s "$API/health")
summary "B1: cluster tservers ALIVE=$(alive_tservers), RF=$(ybadmin get_universe_config | grep -o '"numReplicas":[0-9]*' | head -1), health=$H"
echo "Saved: $OUT"
