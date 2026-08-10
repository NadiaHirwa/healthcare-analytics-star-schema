#!/usr/bin/env bash
# Runs each of the 4 star schema queries in sql/star_queries.sql
# individually, timing each in milliseconds and saving its
# EXPLAIN ANALYZE plan to output/sq<N>.txt. Mirrors run_queries.sh
# exactly, pointed at the star schema file instead of the OLTP one.
set -euo pipefail

cd "$(dirname "$0")/.."

if [ -f .env ]; then
  set -a
  source .env
  set +a
fi

CONTAINER="healthcare_analytics_db"
DATABASE="${MYSQL_DATABASE:-healthcare_analytics}"
SQL_FILE="sql/star_queries.sql"
OUTPUT_DIR="output"

mkdir -p "$OUTPUT_DIR"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

awk -v tmp="$TMP_DIR" '
  /^-- Question [0-9]+:/ { n++ }
  n > 0 { print > (tmp "/sq" n ".sql") }
' "$SQL_FILE"

for i in 1 2 3 4; do
  query_file="$TMP_DIR/sq$i.sql"
  if [ ! -f "$query_file" ]; then
    echo "SQ$i: no query found (expected '-- Question $i:' in $SQL_FILE)" >&2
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
    printf 'SQ%d: %d ms\n\n' "$i" "$elapsed_ms"
    cat "$plan_file"
  } > "$OUTPUT_DIR/sq$i.txt"

  printf 'SQ%d: %5d ms  ->  %s/sq%d.txt\n' "$i" "$elapsed_ms" "$OUTPUT_DIR" "$i"
done