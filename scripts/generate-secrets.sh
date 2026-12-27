#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

if (($# > 1)); then
  echo "Usage: $0 [output-file]" >&2
  exit 2
fi

output_file=${1:-"$repo_root/.env"}
if [[ "$output_file" != /* ]]; then
  output_file="$PWD/$output_file"
fi

if [[ -e "$output_file" || -L "$output_file" ]]; then
  echo "Refusing to overwrite $output_file" >&2
  exit 1
fi

if ! command -v openssl >/dev/null 2>&1; then
  echo "openssl is required to generate secrets." >&2
  exit 1
fi

output_dir=$(dirname -- "$output_file")
if [[ ! -d "$output_dir" ]]; then
  echo "Output directory does not exist: $output_dir" >&2
  exit 1
fi

postgres_password=$(openssl rand -hex 32)
redis_password=$(openssl rand -hex 32)
jwt_secret=$(openssl rand -hex 64)
internal_token=$(openssl rand -hex 32)
admin_password=$(openssl rand -hex 32)

umask 077
temporary_file=$(mktemp "$output_file.tmp.XXXXXX")
trap 'rm -f -- "$temporary_file"' EXIT

cat >"$temporary_file" <<EOF
POSTGRES_USER=app
POSTGRES_PASSWORD=$postgres_password
POSTGRES_DB=postgres
REDIS_PASSWORD=$redis_password
JWT_SECRET=$jwt_secret
INTERNAL_TOKEN=$internal_token
ADMIN_EMAIL=admin@shop.local
ADMIN_PASSWORD=$admin_password
GATEWAY_PORT=8080
EOF

chmod 600 "$temporary_file"
if ! ln -- "$temporary_file" "$output_file"; then
  echo "Could not create $output_file; it may already exist." >&2
  exit 1
fi

rm -- "$temporary_file"
trap - EXIT
printf 'Generated %s with mode 600. Keep it private and do not commit it.\n' "$output_file"
