#!/usr/bin/env bash
# B9. Load test at three levels (1, 5, 10 concurrent clients, 50 requests each,
#     1.00 transfers, unique keys), raw output + CSV + SVG chart + environment record.
. "$(dirname "$0")/common.sh"
OUT="$EV/09-load.txt"; log_to "$OUT"
hr "B9 start $(ts)"
if [ -z "${LOAD_SENDER:-}" ]; then
  save_state LOAD_SENDER "$(acct "LoadSender-$RUN_ID" 50000.00)"
  save_state LOAD_RECEIVER "$(acct "LoadReceiver-$RUN_ID" 0)"
fi
hr "environment"
sw_vers 2>/dev/null; echo "CPU: $(sysctl -n machdep.cpu.brand_string 2>/dev/null), cores $(sysctl -n hw.ncpu 2>/dev/null), RAM $(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824 )) GB"
docker version --format 'Docker {{.Server.Version}}'; docker compose version
echo "Docker VM: $(docker info --format '{{.NCPU}} CPUs, {{.MemTotal}} bytes')"
echo "WORKER_DELAY_SECONDS=$WORKER_DELAY_SECONDS LEASE_SECONDS=$LEASE_SECONDS  3 YB nodes, 2 workers"
echo "client runs inside the api container (scripts/load_transfers.py), API_URL=http://localhost:8000"
docker compose ps --format '{{.Service}} {{.Status}}'
RAW="$EV/09-load-raw.txt"; : > "$RAW"
for c in 1 5 10; do
  say "level: REQUEST_COUNT=50 CONCURRENCY=$c"
  docker compose exec -T -e API_URL=http://localhost:8000 -e ADMIN_TOKEN -e SENDER_ID="$LOAD_SENDER" \
    -e RECEIVER_ID="$LOAD_RECEIVER" -e REQUEST_COUNT=50 -e CONCURRENCY=$c \
    api python scripts/load_transfers.py | tee -a "$RAW"
  sleep 5
done
python3 "$(dirname "$0")/load_chart.py" "$RAW" "$EV/09-load.csv" "$EV/09-load-chart.svg"
docker stats --no-stream --format '{{.Name}} cpu={{.CPUPerc}} mem={{.MemUsage}}' | tee "$EV/09-docker-stats.txt"
summary "B9 load (50 req per level): $(tr '\n' ' ' < "$RAW")"
