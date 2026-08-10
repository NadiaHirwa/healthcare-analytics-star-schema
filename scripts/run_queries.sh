#!/usr/bin/env bash
# Runs each of the 4 business questions in sql/query_analysis_queries.sql
# individually against the OLTP schema, timing each in milliseconds and
# saving its EXPLAIN ANALYZE plan to output/q<N>.txt.
set -euo pipefail

cd "$(dirname "$0")/.."

if [ -f .env ]; then
  set -a
  source .env
  set +a
fi

CONTAINER="healthcare_analytics_db"
DATABASE="${MYSQL_DATABASE:-healthcare_analytics}"
SQL_FILE="sql/query_analysis_queries.sql"
OUTPUT_DIR="output"

mkdir -p "$OUTPUT_DIR"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Split the file into one .sql per "-- Question N:" block.
awk -v tmp="$TMP_DIR" '
  /^-- Question [0-9]+:/ { n++ }
  n > 0 { print > (tmp "/q" n ".sql") }
' "$SQL_FILE"

for i in 1 2 3 4; do
  query_file="$TMP_DIR/q$i.sql"
  if [ ! -f "$query_file" ]; then
    echo "Q$i: no query found (expected '-- Question $i:' in $SQL_FILE)" >&2
    continue
  fi

  plan_file="$TMP_DIR/plan$i.txt"
  start_ms=$(date +%s%3N)
  docker exec -i -e MYSQL_PWD="$MYSQL_ROOT_PASSWORD" "$CONTAINER" \
    mysql -u root --raw "$DATABASE" < "$query_file" \
    | tail -n +2 > "$plan_file"
  end_ms=$(date +%s%3N)
  elapsed_ms=$((end_ms - start_ms))

  {
    printf 'Q%d: %d ms\n\n' "$i" "$elapsed_ms"
    cat "$plan_file"
  } > "$OUTPUT_DIR/q$i.txt"

  printf 'Q%d: %5d ms  ->  %s/q%d.txt\n' "$i" "$elapsed_ms" "$OUTPUT_DIR" "$i"
done
