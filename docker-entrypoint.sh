#!/bin/sh
set -eu

TEMPLATE="/etc/nginx/templates/default.conf.template"
OUTPUT="/etc/nginx/conf.d/default.conf"

REDMINE_UPSTREAM="${REDMINE_UPSTREAM:-https://redmine.example.com}"
REDMINE_UPSTREAM="$(printf '%s' "$REDMINE_UPSTREAM" | sed 's:/*$::')"

# Escape regex metacharacters in literal host strings (only dot is a regex wildcard in hostnames)
escape_regex() {
  printf '%s' "$1" | sed 's/[.]/\\./g'
}

# 1. Build ALLOWED_REDMINE_HOSTS map rules
# When unset/empty, default to only the host[:port] of REDMINE_UPSTREAM (safe default for public VPS).
# Set ALLOWED_REDMINE_HOSTS="*" ONLY on trusted private/intranet networks.
ALLOWED_HOSTS_RAW="${ALLOWED_REDMINE_HOSTS:-}"
if [ -z "$ALLOWED_HOSTS_RAW" ]; then
  DEFAULT_HOST="$(printf '%s' "$REDMINE_UPSTREAM" | sed -E 's#^https?://([^/]+).*#\1#')"
  ALLOWED_HOSTS_RAW="$DEFAULT_HOST"
  echo "[redmine-field] ALLOWED_REDMINE_HOSTS not set; restricting X-Redmine-Target to default upstream host: ${DEFAULT_HOST}"
else
  echo "[redmine-field] ALLOWED_REDMINE_HOSTS=${ALLOWED_HOSTS_RAW}"
fi

ALLOWED_MAP_FILE="/tmp/allowed_redmine_map.conf"
: > "$ALLOWED_MAP_FILE"

OLD_IFS="$IFS"
IFS=','
for raw_entry in $ALLOWED_HOSTS_RAW; do
  entry="$(printf '%s' "$raw_entry" | tr -d ' \t\r\n')"
  [ -z "$entry" ] && continue

  if [ "$entry" = "*" ]; then
    printf '    "~*^https?://[A-Za-z0-9._:-]+(?:/[^\\s?#]*)?$" 1;\n' >> "$ALLOWED_MAP_FILE"
    echo "[redmine-field] WARNING: ALLOWED_REDMINE_HOSTS=* allows arbitrary HTTP(S) proxy targets. Do NOT use on a public VPS."
    continue
  fi

  # Strip optional scheme or path if user supplied a full URL in the list
  entry="$(printf '%s' "$entry" | sed -E 's#^https?://##; s#/.*$##')"
  [ -z "$entry" ] && continue

  case "$entry" in
    \*.*)
      suffix="${entry#\*.}"
      case "$suffix" in
        *:*)
          escaped_suffix="$(escape_regex "$suffix")"
          printf '    "~*^https?://[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)*\\.%s(?:/[^\\s?#]*)?$" 1;\n' "$escaped_suffix" >> "$ALLOWED_MAP_FILE"
          ;;
        *)
          escaped_suffix="$(escape_regex "$suffix")"
          printf '    "~*^https?://[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)*\\.%s(?::[0-9]+)?(?:/[^\\s?#]*)?$" 1;\n' "$escaped_suffix" >> "$ALLOWED_MAP_FILE"
          ;;
      esac
      ;;
    *:*)
      escaped_entry="$(escape_regex "$entry")"
      printf '    "~*^https?://%s(?:/[^\\s?#]*)?$" 1;\n' "$escaped_entry" >> "$ALLOWED_MAP_FILE"
      ;;
    *)
      escaped_entry="$(escape_regex "$entry")"
      printf '    "~*^https?://%s(?::[0-9]+)?(?:/[^\\s?#]*)?$" 1;\n' "$escaped_entry" >> "$ALLOWED_MAP_FILE"
      ;;
  esac
done
IFS="$OLD_IFS"

# 2. Build optional CORS_ALLOWED_ORIGINS map rules (empty = same-origin only)
CORS_ORIGINS_RAW="${CORS_ALLOWED_ORIGINS:-}"
CORS_MAP_FILE="/tmp/cors_allowed_map.conf"
: > "$CORS_MAP_FILE"

if [ -n "$CORS_ORIGINS_RAW" ]; then
  echo "[redmine-field] CORS_ALLOWED_ORIGINS=${CORS_ORIGINS_RAW}"
  OLD_IFS="$IFS"
  IFS=','
  for raw_origin in $CORS_ORIGINS_RAW; do
    origin="$(printf '%s' "$raw_origin" | tr -d ' \t\r\n' | sed 's:/*$::')"
    [ -z "$origin" ] && continue
    printf '    "%s" $http_origin;\n' "$origin" >> "$CORS_MAP_FILE"
  done
  IFS="$OLD_IFS"
fi

# 3. Read container DNS resolvers (wrap IPv6 addresses in brackets for Nginx)
RESOLVERS="$(awk '/^nameserver/{if ($2 ~ /:/) printf "[%s] ", $2; else printf "%s ", $2}' /etc/resolv.conf | sed 's/ *$//')"
if [ -z "$RESOLVERS" ]; then
  RESOLVERS="127.0.0.11 8.8.8.8"
fi

# 4. Render final Nginx config
awk -v upstream="$REDMINE_UPSTREAM" \
    -v resolvers="$RESOLVERS" \
    -v allowed_file="$ALLOWED_MAP_FILE" \
    -v cors_file="$CORS_MAP_FILE" '
  {
    gsub(/__REDMINE_UPSTREAM__/, upstream)
    gsub(/__DNS_RESOLVERS__/, resolvers)
    if ($0 ~ /__ALLOWED_REDMINE_MAP_RULES__/) {
      while ((getline line < allowed_file) > 0) print line
      close(allowed_file)
      next
    }
    if ($0 ~ /__CORS_ALLOWED_ORIGIN_RULES__/) {
      while ((getline line < cors_file) > 0) print line
      close(cors_file)
      next
    }
    print
  }
' "$TEMPLATE" > "$OUTPUT"

rm -f "$ALLOWED_MAP_FILE" "$CORS_MAP_FILE"

nginx -t
exec nginx -g 'daemon off;'
