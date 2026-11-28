#!/bin/sh
# Configuration & init.d entry point for WakeUpTvApp.
#   - init.d / CLI mode: wakeuptvapp_config.sh start|stop|restart
#   - httpdb Web mode:   wakeuptvapp_config.sh <numeric_id> web_apply|save_params|stop

. /koolshare/scripts/base.sh
. /koolshare/scripts/wakeuptvapp_lib.sh

save_normalized_conf() {
    load_conf
    dbus set "wakeuptvapp_target=$TARGET"
    dbus set "wakeuptvapp_package=$PKG_RAW"
    dbus set "wakeuptvapp_interval=$INTERVAL"
    dbus set "wakeuptvapp_ping_interval=$PING_INTERVAL"
    dbus set "wakeuptvapp_enable=$ENABLE"
    # If package explicitly includes an Activity (pkg/Activity), sync it into wakeuptvapp_activity.
    # Otherwise keep existing cached Activity only when it belongs to current PKG (load_conf already clears mismatched ones).
    if [ -n "$EXPLICIT_COMP" ]; then
        SAVED_ACTIVITY="$EXPLICIT_COMP"
    fi
    dbus set "wakeuptvapp_activity=$SAVED_ACTIVITY"
}

# 1. init.d / CLI calls (called synchronously by ks-wan-start.sh).
case "$1" in
    start)
        load_conf
        if [ "$AUTOSTART" != "1" ]; then
            # Match koolshare convention (e.g. LookCat): when autostart is off,
            # clear the enable flag too so the UI does not report a false
            # "switch on but daemon not running" error after reboot.
            wst_log "系统启动触发：开机启动已关闭，跳过自动启动并关闭监控开关"
            dbus set wakeuptvapp_enable="0"
            save_app_state "stopped" "" 0
            exit 0
        fi
        if [ "$ENABLE" = "1" ]; then
            stop_daemon
            wst_log "系统启动触发：开机启动已开启，拉起守护进程"
            start_daemon_bg
        else
            wst_log "系统启动触发：开机启动已开启，但监控开关当前为关闭，不启动"
        fi
        exit 0
        ;;
    stop)
        stop_daemon
        exit 0
        ;;
    restart)
        stop_daemon
        load_conf
        if [ "$ENABLE" = "1" ]; then
            start_daemon_bg
        fi
        exit 0
        ;;
esac

# 2. httpdb API calls: $1 must be a 1..8 digit request ID.
case "$1" in
    ''|*[!0-9]*) exit 1 ;;
esac
[ "${#1}" -le 8 ] || exit 1

case "$2" in
    set_log_enabled)
        # httpdb writes posted fields to DBus before invoking the script.
        le=$(sanitize_num "$(dbus get wakeuptvapp_log_enabled)")
        [ "$le" != "1" ] && le="0"
        dbus set wakeuptvapp_log_enabled="$le"
        if [ "$le" = "1" ]; then
            : > "$LOG_FILE" 2>/dev/null
            wst_log "日志开关已开启，后续事件将写入日志"
        else
            wst_log "日志开关已关闭，后续事件不再写入日志"
            : > "$LOG_FILE" 2>/dev/null
        fi
        http_response "log_enabled_saved"
        ;;
    set_verbose)
        # httpdb writes posted fields to DBus before invoking the script.
        vb=$(sanitize_num "$(dbus get wakeuptvapp_verbose)")
        [ "$vb" != "1" ] && vb="0"
        dbus set wakeuptvapp_verbose="$vb"
        if [ "$vb" = "1" ]; then
            wst_log "详细日志已开启"
        else
            wst_log "详细日志已关闭"
        fi
        http_response "verbose_saved"
        ;;
    set_autostart)
        # httpdb writes posted fields to DBus before invoking the script.
        ast=$(sanitize_num "$(dbus get wakeuptvapp_autostart)")
        [ "$ast" != "1" ] && ast="0"
        dbus set wakeuptvapp_autostart="$ast"
        if [ "$ast" = "1" ]; then
            wst_log "开机启动已开启：路由器重启后将自动开启监控"
        else
            wst_log "开机启动已关闭：路由器重启后不再自动开启监控"
        fi
        http_response "autostart_saved"
        ;;
    web_apply)
        save_normalized_conf
        stop_daemon
        if [ "$ENABLE" = "1" ]; then
            # Step 1: check local adb binary on enable. If missing/unusable, log and auto-disable.
            if ! probe_adb; then
                wst_log "开启监控失败 - adb 不可用 [$ADB_STATE]: $ADB_DETAIL"
                wst_log "已自动将【监控服务开启】切回关闭状态，请检查 /koolshare/bin/adb 后重试"
                dbus set wakeuptvapp_enable="0"
                save_app_state "adb_error" "" 0
                http_response "adb_failed"
                exit 0
            fi
            # Step 2: ping TV once; daemon will immediately run adb App check if online,
            # or wait and retry every PING_INTERVAL seconds if offline.
            host=$(get_host "$TARGET")
            if ping_tv "$host"; then
                wst_log "开启监控服务：adb 正常 ($ADB_PATH)，TV $host 在线 (${PING_MS:-ok})，启动守护并检测"
            else
                wst_log "开启监控服务：adb 正常 ($ADB_PATH)，当前 TV $host 离线，跳过本次 App 检测，启动守护等待上线"
                save_app_state "tv_offline" "" 0
            fi
            start_daemon_bg
        else
            wst_log "保存配置（监控服务未开启）"
        fi
        http_response "saved"
        ;;
    save_params)
        save_normalized_conf
        if [ "$ENABLE" = "1" ]; then
            stop_daemon
            wst_log "参数已保存，重启监控服务使新参数生效 (target=$TARGET, pkg=$PKG, act=${SAVED_ACTIVITY:-自动探测}, ping=${PING_INTERVAL}s, app=${INTERVAL}min)"
            start_daemon_bg
        else
            wst_log "参数已保存 (target=$TARGET, pkg=$PKG, act=${SAVED_ACTIVITY:-自动探测}, ping=${PING_INTERVAL}s, app=${INTERVAL}min，监控服务当前关闭)"
        fi
        http_response "params_saved"
        ;;
    stop)
        dbus set wakeuptvapp_enable="0"
        stop_daemon
        wst_log "监控服务已关闭"
        http_response "stopped"
        ;;
    *)
        http_response "invalid_action"
        ;;
esac
