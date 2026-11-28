#!/bin/sh
# WakeUpTvApp background daemon.
# Retry backoff schedule when TV comes online (or App check fails):
#   - Stage 1: every 5s, up to 10 consecutive failed checks
#   - Stage 2: every 10s, up to 5 consecutive failed checks
#   - Stage 3: regular INTERVAL minutes (default 3 min)
# As soon as App is detected running or successfully woken, resets to regular INTERVAL minutes.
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
    local retry_fails=0
    local tv_first=0 tv_last=0
    local host now need_check app_wait_secs secs rc
    load_tv_state
    tv_first="${TV_ONLINE_SINCE:-0}"
    tv_last="${TV_LAST_SEEN:-0}"

    while [ "$ENABLE" = "1" ]; do
        load_conf
        [ "$ENABLE" != "1" ] && break

        host=$(get_host "$TARGET")

        if ping_tv "$host"; then
            now=$(date +%s)
            if [ "$was_online" != "1" ]; then
                wst_log "设备 $host 已上线 (${PING_MS:-ok})，立即检查并唤醒App"
                was_online=1
                last_app_check=0
                retry_fails=0
                tv_first="$now"
                tv_last="$now"
                save_tv_state "$tv_first" "$tv_last"
            else
                tv_last="$now"
                save_tv_state "$tv_first" "$tv_last"
            fi

            # Determine required interval before next App check based on consecutive failures:
            #   retry_fails 1..9   -> 5s  (Stage 1: 10 consecutive checks at 5s cadence)
            #   retry_fails 10..14 -> 10s (Stage 2: 5 consecutive checks at 10s cadence)
            #   retry_fails 0 or >=15 -> INTERVAL * 60 (regular 3-minute cadence)
            if [ "$retry_fails" -gt 0 ] && [ "$retry_fails" -lt 10 ]; then
                app_wait_secs=5
            elif [ "$retry_fails" -ge 10 ] && [ "$retry_fails" -lt 15 ]; then
                app_wait_secs=10
            else
                app_wait_secs=$((INTERVAL * 60))
            fi

            need_check=0
            if [ "$last_app_check" -eq 0 ]; then
                need_check=1
            elif [ $((now - last_app_check)) -ge "$app_wait_secs" ]; then
                need_check=1
            fi

            if [ "$need_check" -eq 1 ]; then
                wst_vlog "==== App 检测开始 target=$TARGET pkg=$PKG fails=$retry_fails wait=${app_wait_secs}s ===="
                ensure_app
                rc=$?
                if [ "$rc" -eq 2 ]; then
                    wst_log "adb 运行异常，自动关闭监控服务"
                    dbus set wakeuptvapp_enable="0"
                    cleanup_own_pid
                    exit 1
                elif [ "$rc" -eq 0 ]; then
                    retry_fails=0
                else
                    retry_fails=$((retry_fails + 1))
                    if [ "$retry_fails" -eq 10 ]; then
                        wst_log "连续 10 次未能检测到/拉起 $PKG，调整为每 10 秒检测一次（连续 5 次）"
                    elif [ "$retry_fails" -eq 15 ]; then
                        wst_log "10 秒阶段连续 5 次仍未成功，恢复按常规间隔 (${INTERVAL} 分钟) 检测"
                    fi
                fi
                last_app_check=$(date +%s)
            fi
        else
            if [ "$was_online" = "1" ]; then
                wst_log "设备 $host 已离线，断开旧 adb 连接并等待重新上线"
                adb_disconnect_quiet "$TARGET"
            fi
            save_app_state "tv_offline" "" 0
            was_online=0
            last_app_check=0
            retry_fails=0
            # Keep last_seen for the offline display, reset first_seen so the
            # next online transition starts a fresh uptime counter.
            tv_first=0
            save_tv_state "$tv_first" "$tv_last"
        fi

        load_conf
        [ "$ENABLE" != "1" ] && break

        # Sleep according to active retry stage when TV is online and retrying;
        # otherwise sleep PING_INTERVAL seconds.
        if [ "$was_online" = "1" ] && [ "$retry_fails" -gt 0 ] && [ "$retry_fails" -lt 10 ]; then
            secs=5
        elif [ "$was_online" = "1" ] && [ "$retry_fails" -ge 10 ] && [ "$retry_fails" -lt 15 ]; then
            secs=10
        else
            secs="$PING_INTERVAL"
            [ -z "$secs" ] && secs=30
        fi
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
