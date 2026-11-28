#!/bin/sh
# WakeUpTvApp background daemon.
# Two decoupled loops:
#   - every PING_INTERVAL seconds: ping check whether the TV is online
#   - once online: check the App immediately, then every INTERVAL minutes
# If adb is missing or cannot execute, auto-disable the service and exit cleanly.

. /koolshare/scripts/base.sh
. /koolshare/scripts/wakeuptvapp_lib.sh

cleanup_own_pid() {
    local cur
    cur=$(sanitize_num "$(cat "$PID_FILE" 2>/dev/null)")
    [ "$cur" = "$$" ] && rm -f "$PID_FILE"
}

start_daemon() {
    echo "$$" > "$PID_FILE"
    trap 'cleanup_own_pid; exit 0' TERM INT

    load_conf
    [ "$ENABLE" != "1" ] && { cleanup_own_pid; exit 0; }

    # Verify adb once on daemon startup; if unavailable, log and auto-disable switch.
    if ! probe_adb; then
        wst_log "守护启动自检失败 - adb 不可用 [$ADB_STATE]: $ADB_DETAIL"
        wst_log "监控服务已自动关闭，修复 adb 后重新打开开关即可"
        save_app_state "adb_error" "" 0
        dbus set wakeuptvapp_enable="0"
        cleanup_own_pid
        exit 1
    fi

    save_app_state "idle" "" 0
    wst_log "守护进程已启动 (PID=$$, ip=$TARGET, pkg=$PKG, ping=${PING_INTERVAL}s, app=${INTERVAL}min)"

    local was_online=0
    local last_app_check=0
    local just_online=0
    local tv_first=0 tv_last=0
    local host now need_check secs rc extra_rc
    load_tv_state
    tv_first="${TV_ONLINE_SINCE:-0}"
    tv_last="${TV_LAST_SEEN:-0}"

    while [ "$ENABLE" = "1" ]; do
        load_conf
        [ "$ENABLE" != "1" ] && break

        host=$(get_host "$TARGET")
        just_online=0

        if ping_tv "$host"; then
            now=$(date +%s)
            if [ "$was_online" != "1" ]; then
                wst_log "设备 $host 已上线 (${PING_MS:-ok})，立即检查并唤醒App"
                was_online=1
                last_app_check=0
                just_online=1
                tv_first="$now"
                tv_last="$now"
                save_tv_state "$tv_first" "$tv_last"
            else
                tv_last="$now"
                save_tv_state "$tv_first" "$tv_last"
            fi

            need_check=0
            if [ "$last_app_check" -eq 0 ]; then
                need_check=1
            elif [ $((now - last_app_check)) -ge $((INTERVAL * 60)) ]; then
                need_check=1
            fi

            if [ "$need_check" -eq 1 ]; then
                wst_vlog "==== target=$TARGET pkg=$PKG interval=${INTERVAL}min ===="
                ensure_app
                rc=$?
                if [ "$rc" -eq 2 ]; then
                    wst_log "adb 运行异常，自动关闭监控服务"
                    dbus set wakeuptvapp_enable="0"
                    cleanup_own_pid
                    exit 1
                fi
                last_app_check=$(date +%s)
            fi

            # Extra one-off check 5s after the TV comes back online.
            # This is independent of the regular INTERVAL-minute cycle:
            # last_app_check is left untouched, so the 3-minute timer keeps
            # counting from the immediate check above.
            if [ "$just_online" = "1" ]; then
                wst_vlog "设备 $host 上线后 5 秒，额外检查一次 App"
                sleep 5
                ensure_app
                extra_rc=$?
                if [ "$extra_rc" -eq 2 ]; then
                    wst_log "adb 运行异常（额外检测），自动关闭监控服务"
                    dbus set wakeuptvapp_enable="0"
                    cleanup_own_pid
                    exit 1
                fi
            fi
        else
            if [ "$was_online" = "1" ]; then
                wst_log "设备 $host 已离线，等待重新上线"
            fi
            save_app_state "tv_offline" "" 0
            was_online=0
            last_app_check=0
            # Keep last_seen for the offline display, reset first_seen so the
            # next online transition starts a fresh uptime counter.
            tv_first=0
            save_tv_state "$tv_first" "$tv_last"
        fi

        load_conf
        [ "$ENABLE" != "1" ] && break
        secs="$PING_INTERVAL"
        [ -z "$secs" ] && secs=30
        sleep "$secs"
    done

    save_app_state "stopped" "" 0
    wst_log "守护进程已退出 (PID=$$)"
    cleanup_own_pid
}

case "$1" in
    once)
        check_once
        ;;
    run|*)
        start_daemon
        ;;
esac
