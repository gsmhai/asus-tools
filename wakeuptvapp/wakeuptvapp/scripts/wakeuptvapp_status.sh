#!/bin/sh
# httpdb status & manual-check endpoint for WakeUpTvApp.
# $1 = request id (1..8 digits), $2 = action (1=status, 2=check_once, 3=clear_log, 4=restart_app).
#
# Regular status refresh (action=1) does NOT repeatedly probe local adb;
# adb is only checked on service enable / first run / manual check.

case "$1" in
    ''|*[!0-9]*) exit 1 ;;
esac
[ "${#1}" -le 8 ] || exit 1

. /koolshare/scripts/base.sh
. /koolshare/scripts/wakeuptvapp_lib.sh

emit_snapshot() {
    local daemon_state device_state host safe_target safe_pkg safe_ver safe_ms safe_act payload
    local safe_tv_first safe_tv_last

    load_conf
    mkdir -p /tmp/upload

    # Seed an initial diagnostic entry if the log file does not exist or is empty.
    if [ ! -s "$LOG_FILE" ]; then
        write_env_diag
    fi

    daemon_state="stopped"
    DAEMON_PID=""
    if daemon_running; then
        daemon_state="running"
    fi

    host=$(get_host "$TARGET")
    device_state="offline"
    if ping_tv "$host"; then
        device_state="online"
    fi

    load_app_state
    if [ "$daemon_state" = "stopped" ] && [ "$APP_STATE_CODE" = "idle" ]; then
        APP_STATE_CODE="stopped"
    fi

    load_tv_state
    safe_tv_first="${TV_ONLINE_SINCE:-0}"
    safe_tv_last="${TV_LAST_SEEN:-0}"
    safe_tv_first=$(printf '%s' "$safe_tv_first" | sed 's/[^0-9]//g')
    safe_tv_last=$(printf '%s' "$safe_tv_last" | sed 's/[^0-9]//g')
    [ -z "$safe_tv_first" ] && safe_tv_first="0"
    [ -z "$safe_tv_last" ] && safe_tv_last="0"

    safe_target=$(printf '%s' "$TARGET" | tr -d '\r\n@"\\')
    safe_pkg=$(printf '%s' "$PKG_RAW" | tr -d '\r\n@"\\')
    safe_ver=$(printf '%s' "$VERSION" | tr -d '\r\n@"\\')
    safe_ms=$(printf '%s' "$PING_MS" | tr -d '\r\n@"\\')
    safe_act=$(printf '%s' "$SAVED_ACTIVITY" | tr -d '\r\n@"\\')

    # Fields:
    # 0=enable 1=target 2=pkg 3=interval 4=ping_interval 5=version 6=reserved
    # 7=daemon 8=device 9=ping_ms 10=reserved 11=daemon_pid
    # 12=app_code 13=app_time 14=app_pid 15=wake_count 16=autostart 17=verbose 18=log_enabled
    # 19=tv_first_seen_epoch 20=tv_last_seen_epoch 21=saved_activity
    payload="${ENABLE}@@${safe_target}@@${safe_pkg}@@${INTERVAL}@@${PING_INTERVAL}@@${safe_ver}@@@@${daemon_state}@@${device_state}@@${safe_ms}@@@@${DAEMON_PID}@@${APP_STATE_CODE}@@${APP_STATE_TIME}@@${APP_STATE_PID}@@${APP_WAKE_COUNT}@@${AUTOSTART}@@${VERBOSE}@@${LOG_ENABLED}@@${safe_tv_first}@@${safe_tv_last}@@${safe_act}"
    http_response "$payload"
}

case "$2" in
    1)
        emit_snapshot
        ;;
    2)
        check_once
        rc=$?
        if [ "$rc" -eq 2 ] && [ "$(dbus get wakeuptvapp_enable)" = "1" ]; then
            dbus set wakeuptvapp_enable="0"
            stop_daemon
            wst_log "adb 不可用，已自动关闭监控服务"
            save_app_state "adb_error" "" 0
        fi
        emit_snapshot
        ;;
    3)
        mkdir -p /tmp/upload
        : > "$LOG_FILE" 2>/dev/null
        wst_log "日志已清空"
        emit_snapshot
        ;;
    4)
        restart_app
        rc=$?
        if [ "$rc" -eq 2 ] && [ "$(dbus get wakeuptvapp_enable)" = "1" ]; then
            dbus set wakeuptvapp_enable="0"
            stop_daemon
            wst_log "adb 不可用，已自动关闭监控服务"
            save_app_state "adb_error" "" 0
        fi
        emit_snapshot
        ;;
    *)
        http_response "invalid_action"
        ;;
esac
