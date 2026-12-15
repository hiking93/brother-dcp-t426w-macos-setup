#!/bin/sh
# Add the Brother DCP-T426W as a normal macOS printer (IPP + PWG Raster, no vendor driver).
set -eu

QUEUE=Brother_DCP_T426W
MODEL="Brother DCP-T426W"
DIR=$(cd "$(dirname "$0")" && pwd)
PPD=$DIR/ppd/$QUEUE.ppd
TESTS=/usr/share/cups/ipptool

usage() {
  cat <<EOF
usage: install.sh [--regenerate] [HOST]
       install.sh --uninstall

  HOST          printer hostname or IP. Without it, Bonjour finds the printer.
  --regenerate  rebuild ppd/ from the live printer before installing
  --uninstall   remove the queue
EOF
}

die() { echo "install.sh: $*" >&2; exit 1; }

queue_exists() { lpstat -v "$1" >/dev/null 2>&1; }

# cupsd deletes a temporary queue when it is idle, and lpadmin cannot make one permanent.
queue_is_temporary() {
  ipptool -tv "ipp://localhost:631/printers/$1" "$TESTS/get-printer-attributes.test" 2>/dev/null |
    grep -q 'printer-is-temporary (boolean) = true'
}

remove_queue() {
  queue_exists "$1" || return 0
  lpadmin -x "$1"
  i=0
  while queue_exists "$1"; do
    i=$((i + 1)); [ "$i" -gt 10 ] && die "could not remove queue $1"
    sleep 1
  done
}

HOST=
REGEN=0
UNINSTALL=0
for arg in "$@"; do
  case $arg in
    -h|--help) usage; exit 0 ;;
    --uninstall) UNINSTALL=1 ;;
    --regenerate) REGEN=1 ;;
    -*) echo "install.sh: unknown option: $arg" >&2; usage >&2; exit 2 ;;
    *) [ -z "$HOST" ] || { echo "install.sh: more than one host given" >&2; exit 2; }
       HOST=$arg ;;
  esac
done

if [ "$UNINSTALL" = 1 ]; then
  queue_exists "$QUEUE" || die "queue $QUEUE is not installed"
  remove_queue "$QUEUE"
  echo "Removed $QUEUE"
  exit 0
fi

if [ -z "$HOST" ]; then
  FOUND=$(ippfind -T 5 _ipp._tcp --txt-ty "$MODEL" -x echo '{service_hostname}' \; | sort -u)
  [ -n "$FOUND" ] || die "no $MODEL found with Bonjour. Pass its hostname or IP."
  if [ "$(printf '%s\n' "$FOUND" | wc -l)" -gt 1 ]; then
    echo "install.sh: more than one $MODEL found. Pass one of these as HOST:" >&2
    printf '  %s\n' $FOUND >&2
    exit 1
  fi
  HOST=$FOUND
fi
URI="ipp://$HOST:631/ipp/print"

TMP=$(mktemp)
LOG=$(mktemp)
REGEN_QUEUE=
cleanup() {
  rm -f "$TMP" "$LOG"
  [ -z "$REGEN_QUEUE" ] || lpadmin -x "$REGEN_QUEUE" 2>/dev/null || true
}
trap cleanup EXIT

if [ "$REGEN" = 1 ]; then
  # cupsd queries the printer and writes an IPP Everywhere PPD for a temporary queue.
  # A separate queue name leaves the installed queue alone if the printer is unreachable.
  REGEN_QUEUE=${QUEUE}_regen
  remove_queue "$REGEN_QUEUE"
  ipptool -q -d name="$REGEN_QUEUE" -d device="$URI" ipp://localhost:631/ \
    "$TESTS/cups-create-local-printer.test" || die "cupsd could not create a queue for $URI"
  i=0
  until [ -s "/etc/cups/ppd/$REGEN_QUEUE.ppd" ]; do
    i=$((i + 1)); [ "$i" -gt 30 ] && die "cupsd did not produce a PPD. Is the printer on?"
    sleep 1
  done
  # Keep the printer's own hostname and the system language out of the saved PPD.
  sed -E -e 's|^\*APSupplies: .*|*APSupplies: "http://PRINTER_HOST/"|' \
    -e '/^\*cupsLanguages:/d' -e '/^\*[a-z]{2}(_[A-Z]{2})?\./d' \
    "/etc/cups/ppd/$REGEN_QUEUE.ppd" > "$TMP"
  grep -q '^\*cupsFilter2:' "$TMP" || die "the generated PPD is incomplete"
  cp "$TMP" "$PPD"
  remove_queue "$REGEN_QUEUE"
  REGEN_QUEUE=
fi

[ -s "$PPD" ] || die "$PPD is missing or empty"
sed "s|PRINTER_HOST|$HOST|" "$PPD" > "$TMP"

if queue_exists "$QUEUE" && queue_is_temporary "$QUEUE"; then
  remove_queue "$QUEUE"
fi

# Right after a queue is deleted, cupsd can also drop a new queue of the same name.
# Add it, wait, and add it again if it is gone.
attempt=0
while :; do
  attempt=$((attempt + 1))
  STATUS=0
  lpadmin -p "$QUEUE" -E -v "$URI" -P "$TMP" -D "$MODEL" -o printer-is-shared=false >"$LOG" 2>&1 || STATUS=$?
  # On success the only output is a deprecation warning for -P, in the system language.
  [ "$STATUS" = 0 ] || { cat "$LOG" >&2; die "lpadmin failed with status $STATUS"; }
  sleep 2
  queue_exists "$QUEUE" && break
  [ "$attempt" -lt 3 ] || die "queue $QUEUE disappeared after lpadmin added it"
done
if queue_is_temporary "$QUEUE"; then die "queue $QUEUE is temporary and will not persist"; fi

lpstat -v "$QUEUE"
