#!/bin/sh
# WakeUpTvApp background daemon.
# Two decoupled loops:
#   - every PING_INTERVAL seconds: ping check whether the TV is online
#   - once online: check the App immediately, then every INTERVAL minutes

. /koolshare/scripts/base.sh
. /koolshare/scripts/wakeuptvapp_lib.sh

start_daemon() {
    echo "$$" > "$PID_FILE"
    trap 'rm -f "$PID_FILE"; exit 0' TERM INT

    load_conf
    [ "$ENABLE" != "1" ] && { rm -f "$PID_FILE"; exit 0; }
    wst_log "守护进程已启动 (PID=$$, target=$TARGET, pkg=$PKG, ping=${PING_INTERVAL}s, app=${INTERVAL}min)"

    local was_online=0
    local last_app_check=0
    local host now need_check secs

    while [ "$ENABLE" = "1" ]; do
        load_conf
        [ "$ENABLE" != "1" ] && break

        host=$(get_host "$TARGET")

        if ping_tv "$host"; then
            if [ "$was_online" != "1" ]; then
                wst_log "设备 $host 已上线 (${PING_MS:-ok})，立即检查 App"
                was_online=1
                last_app_check=0
            fi

            now=$(date +%s)
            need_check=0
            if [ "$last_app_check" -eq 0 ]; then
                need_check=1
            elif [ $((now - last_app_check)) -ge $((INTERVAL * 60)) ]; then
                need_check=1
            fi

            if [ "$need_check" -eq 1 ]; then
                wst_log "==== App 检查开始 target=$TARGET pkg=$PKG interval=${INTERVAL}min ===="
                ensure_app
                wst_log "==== App 检查结束 ===="
                last_app_check=$(date +%s)
            fi
        else
            if [ "$was_online" = "1" ]; then
                wst_log "设备 $host 已离线，等待重新上线"
            fi
            was_online=0
            last_app_check=0
        fi

        load_conf
        [ "$ENABLE" != "1" ] && break
        secs="$PING_INTERVAL"
        [ -z "$secs" ] && secs=30
        sleep "$secs"
    done

    wst_log "守护进程已退出 (PID=$$)"
    rm -f "$PID_FILE"
}

case "$1" in
    once)
        check_once
        ;;
    run|*)
        start_daemon
        ;;
esac
