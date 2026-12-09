#!/usr/bin/env bash
# ocr.sh — turn a scan (PDF or image) into text with DharmaMitra's OCR.
#
# High-quality OCR for Tibetan (dbu can and dbu med, pecha and modern print) and for Sanskrit and
# other Indic-script material. Uploads one file, waits for the job, and writes the recognised text.
# Unauthenticated. The job runs on the server: a page takes a few seconds, a long PDF several minutes.
#
# Usage:
#   ./scripts/ocr.sh scan.pdf --out sources/mytext.bo.txt
#   ./scripts/ocr.sh folio.jpg --model bdrc-mitra
#   ./scripts/ocr.sh edition.pdf --model surya-mitra --iast --out sources/mytext.sa.txt
#
# Options:
#   --model auto|bdrc-mitra|surya-mitra   auto (default) looks at the pages and picks: bdrc-mitra for
#                                         Tibetan, surya-mitra for Indic scripts. Name one to force it.
#   --out FILE                            write the text to FILE (default: stdout)
#   --wylie                               give Tibetan as Wylie transliteration instead of Unicode
#   --iast                                give Devanagari as IAST transliteration
#   --instruction TEXT                    a free-form note to the OCR, at most 1000 characters
#   --timeout SECONDS                     give up waiting after this long (default 1800)
#   --endpoint URL                        override the API base
#
# Input: one PDF, JPEG, PNG or WebP. The server has a page limit per request (the site names 200 pages
# for Tibetan); past it the job fails with a message that says the limit: split the PDF and run the
# parts one after another. It also allows two jobs at a time per network address, so do not start
# runs in parallel.
#
# Progress goes to stderr. Exit status: 0 text written, 1 the job failed or was refused, 2 bad usage,
# 3 timed out (the job is cancelled).

set -euo pipefail

BASE="${DHARMAMITRA_OCR_URL:-https://dharmamitra.org/api-search/ocr}"
FILE="" OUT="" MODEL="auto" WYLIE="false" IAST="false" INSTRUCTION="" TIMEOUT=1800

while [[ $# -gt 0 ]]; do
  case "$1" in
    --model)       MODEL="$2"; shift 2 ;;
    --out)         OUT="$2"; shift 2 ;;
    --wylie)       WYLIE="true"; shift ;;
    --iast)        IAST="true"; shift ;;
    --instruction) INSTRUCTION="$2"; shift 2 ;;
    --timeout)     TIMEOUT="$2"; shift 2 ;;
    --endpoint)    BASE="$2"; shift 2 ;;
    -h|--help)     sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)            echo "ocr.sh: unknown option: $1" >&2; exit 2 ;;
    *)             if [[ -n "$FILE" ]]; then echo "ocr.sh: one file per run; got a second: $1" >&2; exit 2; fi
                   FILE="$1"; shift ;;
  esac
done

BASE="${BASE%/}"
if [[ -z "$FILE" ]]; then echo "ocr.sh: no file given. See --help." >&2; exit 2; fi
if [[ ! -f "$FILE" ]]; then echo "ocr.sh: no such file: $FILE" >&2; exit 2; fi
case "$MODEL" in
  auto|bdrc-mitra|surya-mitra) ;;
  *) echo "ocr.sh: --model must be auto, bdrc-mitra or surya-mitra" >&2; exit 2 ;;
esac
if ! command -v jq >/dev/null 2>&1; then echo "ocr.sh: jq is required" >&2; exit 2; fi

# curl guesses the content type from the extension; say it outright so that an odd name still works.
LOWER=$(printf '%s' "$FILE" | tr '[:upper:]' '[:lower:]')
case "$LOWER" in
  *.pdf)        TYPE="application/pdf" ;;
  *.jpg|*.jpeg) TYPE="image/jpeg" ;;
  *.png)        TYPE="image/png" ;;
  *.webp)       TYPE="image/webp" ;;
  *) echo "ocr.sh: $FILE is not a PDF, JPEG, PNG or WebP" >&2; exit 2 ;;
esac

# The error text the server sent, whichever field it used.
message() { jq -r '.error // .message // (.detail | if type == "string" then . else tostring end) // empty' 2>/dev/null || true; }

TMP=$(mktemp)
JOB=""
cleanup() { rm -f "$TMP"; }
cancel() {
  if [[ -n "$JOB" ]]; then curl -sS --max-time 20 -o /dev/null -X POST "$BASE/cancel/$JOB" || true; fi
}
trap cleanup EXIT
trap 'echo "ocr.sh: interrupted, cancelling the job" >&2; cancel; exit 130' INT TERM

# A copy under a plain name: curl reads , ; and " in a -F path as syntax.
NAME=$(basename "$FILE" | tr -c 'A-Za-z0-9._-' '_')
UPLOAD_DIR=$(mktemp -d)
cp "$FILE" "$UPLOAD_DIR/$NAME"
cleanup() { rm -f "$TMP"; rm -rf "$UPLOAD_DIR"; }

QUERY=$(jq -rn --arg m "$MODEL" --arg w "$WYLIE" --arg i "$IAST" --arg n "$INSTRUCTION" \
  '"model=\($m|@uri)&transliterate_tibetan_to_wylie=\($w)&transliterate_devanagari_to_iast=\($i)"
   + (if $n == "" then "" else "&instruction=\($n|@uri)" end)')

echo "ocr.sh: uploading $(basename "$FILE") (model: $MODEL)" >&2
CODE=$(curl -sS --max-time 900 -o "$TMP" -w '%{http_code}' -X POST "$BASE/?$QUERY" \
  -F "file=@$UPLOAD_DIR/$NAME;type=$TYPE") || { echo "ocr.sh: upload failed" >&2; exit 1; }
if [[ "$CODE" != "202" && "$CODE" != "200" ]]; then
  echo "ocr.sh: the server refused the job (HTTP $CODE): $(message < "$TMP")" >&2
  if [[ "$CODE" == "429" ]]; then echo "ocr.sh: that is a rate limit. Wait for running jobs to finish, or try again later." >&2; fi
  exit 1
fi
JOB=$(jq -r '.job_id // empty' "$TMP")
if [[ -z "$JOB" ]]; then echo "ocr.sh: no job id in the reply: $(head -c 300 "$TMP")" >&2; exit 1; fi

START=$(date +%s)
LAST=""
while :; do
  sleep 3
  if (( $(date +%s) - START > TIMEOUT )); then
    echo "ocr.sh: no result after ${TIMEOUT}s, cancelling the job" >&2; cancel; exit 3
  fi
  CODE=$(curl -sS --max-time 60 -o "$TMP" -w '%{http_code}' "$BASE/status/$JOB") || continue  # a dropped poll: ask again
  if [[ "$CODE" != "200" ]]; then
    echo "ocr.sh: status check failed (HTTP $CODE): $(message < "$TMP")" >&2; exit 1
  fi
  STATUS=$(jq -r '.status' "$TMP")
  PROGRESS=$(jq -r '"\(.status) \(.pages_processed)/\(.total_pages)"' "$TMP")
  if [[ "$PROGRESS" != "$LAST" ]]; then echo "ocr.sh: $PROGRESS pages" >&2; LAST="$PROGRESS"; fi
  case "$STATUS" in
    completed) break ;;
    failed)    echo "ocr.sh: the job failed: $(jq -r '.error // "no reason given"' "$TMP")" >&2; exit 1 ;;
    cancelled) echo "ocr.sh: the job was cancelled" >&2; exit 1 ;;
  esac
done

# Short results come inside the status reply; long ones are a file to fetch.
RESULT=$(mktemp)
cleanup() { rm -f "$TMP" "$RESULT"; rm -rf "$UPLOAD_DIR"; }
if [[ "$(jq -r '.result != null' "$TMP")" == "true" ]]; then
  jq -r '.result.extracted_text' "$TMP" > "$RESULT"
else
  CODE=$(curl -sS --max-time 300 -o "$RESULT" -w '%{http_code}' "$BASE/result/$JOB")
  if [[ "$CODE" != "200" ]]; then
    echo "ocr.sh: could not fetch the result (HTTP $CODE): $(message < "$RESULT")" >&2; exit 1
  fi
fi
PAGES=$(jq -r '.total_pages' "$TMP")
if [[ ! -s "$RESULT" ]]; then echo "ocr.sh: the job finished but returned no text ($PAGES pages)" >&2; exit 1; fi

if [[ -n "$OUT" ]]; then
  mkdir -p "$(dirname "$OUT")"
  cp "$RESULT" "$OUT"
  echo "ocr.sh: $PAGES pages, $(wc -c < "$OUT" | tr -d ' ') bytes -> $OUT" >&2
else
  cat "$RESULT"
fi
