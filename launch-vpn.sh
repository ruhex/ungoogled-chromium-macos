#!/usr/bin/env bash

set -euo pipefail

# Launch custom ungoogled-chromium with native OS/ICU timezone (TZ) and optional
# language matching your active VPN exit — no detectable JS prototype spoofing.
#
# Usage:
#   ./launch-vpn.sh                     # Auto-detect timezone from current VPN IP
#   ./launch-vpn.sh Europe/Amsterdam    # Use explicit IANA timezone
#   ./launch-vpn.sh --lang en-US        # Auto-detect timezone + set Accept-Language

_root_dir="$(cd "$(dirname "$0")" && pwd)"
_tz=""
_lang=""
_extra_args=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --lang)
      _lang="$2"
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 [--lang LOCALE] [IANA_TIMEZONE] [-- extra Chromium args]"
      echo "Examples:"
      echo "  $0"
      echo "  $0 Europe/Amsterdam --lang en-US"
      exit 0
      ;;
    --)
      shift
      _extra_args+=("$@")
      break
      ;;
    *)
      if [[ -z "$_tz" ]]; then
        _tz="$1"
      else
        _extra_args+=("$1")
      fi
      shift
      ;;
  esac
done

if [[ -z "$_tz" ]]; then
  echo "Detecting timezone of current exit IP..."
  _tz="$(curl -fsSL --max-time 5 https://ipapi.co/timezone/ 2>/dev/null | tr -d '[:space:]' || true)"
  if [[ -z "$_tz" || "$_tz" == *"Undefined"* || "$_tz" == *"error"* ]]; then
    _tz="$(curl -fsSL --max-time 5 https://ipwho.is/ 2>/dev/null | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("timezone",{}).get("id",""))' 2>/dev/null || true)"
  fi
  if [[ -z "$_tz" ]]; then
    echo "Could not auto-detect timezone; falling back to UTC." >&2
    _tz="UTC"
  fi
fi

# Prefer installed /Applications/Chromium.app, fall back to freshly built app
_app=""
if [[ -x "/Applications/Chromium.app/Contents/MacOS/Chromium" ]]; then
  _app="/Applications/Chromium.app/Contents/MacOS/Chromium"
elif [[ -x "$_root_dir/build/src/out/Default/Chromium.app/Contents/MacOS/Chromium" ]]; then
  _app="$_root_dir/build/src/out/Default/Chromium.app/Contents/MacOS/Chromium"
else
  echo "Chromium.app not found in /Applications or build/src/out/Default." >&2
  exit 1
fi

_cmd_args=()
if [[ -n "$_lang" ]]; then
  _cmd_args+=("--lang=$_lang")
fi
if [[ ${#_extra_args[@]} -gt 0 ]]; then
  _cmd_args+=("${_extra_args[@]}")
fi

echo "Launching $_app with TZ=$_tz ${_lang:+(lang=$_lang)}"
TZ="$_tz" exec "$_app" "${_cmd_args[@]}"
