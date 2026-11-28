#!/bin/sh
# httpdb status & manual-check endpoint for WakeUpTvApp.
# $1 = request id (1..8 digits), $2 = action (1=status, 2=check_once, 3=clear_log).
#
# Returns a tiny, pure-ASCII "@@"-separated snapshot (no quotes, no backslashes,
# no newlines, no log text). The web UI reads logs via GET /_temp/wakeuptvapp_log.txt.

case "$1" in
    ''|*[!0-9]*) exit 1 ;;
esac
[ "${#1}" -le 8 ] || exit 1

. /koolshare/scripts/base.sh
. /koolshare/scripts/wakeuptvapp_lib.sh

emit_snapshot() {
    local daemon_state device_state host safe_target safe_pkg safe_ver safe_ms safe_adb_path payload

    load_conf
    mkdir -p /tmp/upload

    # Seed an initial diagnostic entry if the log file does not exist or is empty.
    if [ ! -s "$LOG_FILE" ]; then
        write_env_diag
    fi

    probe_adb >/dev/null 2>&1

    daemon_state="stopped"
    if daemon_running; then
        daemon_state="running"
    fi

    host=$(get_host "$TARGET")
    device_state="offline"
    if ping_tv "$host"; then
        device_state="online"
    fi

    safe_target=$(printf '%s' "$TARGET" | tr -d '\r\n@"\\')
    safe_pkg=$(printf '%s' "$PKG" | tr -d '\r\n@"\\')
    safe_ver=$(printf '%s' "$VERSION" | tr -d '\r\n@"\\')
    safe_ms=$(printf '%s' "$PING_MS" | tr -d '\r\n@"\\')
    safe_adb_path=$(printf '%s' "$ADB_PATH" | tr -d '\r\n@"\\')

    # Fields: 0=enable 1=target 2=pkg 3=interval 4=ping_interval 5=version 6=adb_state 7=daemon 8=device 9=ping_ms 10=adb_path
    payload="${ENABLE}@@${safe_target}@@${safe_pkg}@@${INTERVAL}@@${PING_INTERVAL}@@${safe_ver}@@${ADB_STATE}@@${daemon_state}@@${device_state}@@${safe_ms}@@${safe_adb_path}"
    http_response "$payload"
}

case "$2" in
    1)
        emit_snapshot
        ;;
    2)
        check_once
        emit_snapshot
        ;;
    3)
        mkdir -p /tmp/upload
        : > "$LOG_FILE" 2>/dev/null
        wst_log "日志已手动清空"
        emit_snapshot
        ;;
    *)
        http_response "invalid_action"
        ;;
esac
