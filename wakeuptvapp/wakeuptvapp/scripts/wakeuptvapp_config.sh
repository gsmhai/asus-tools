#!/bin/sh
# Configuration & init.d entry point for WakeUpTvApp.
#   - init.d / CLI mode: wakeuptvapp_config.sh start|stop|restart
#   - httpdb Web mode:   wakeuptvapp_config.sh <numeric_id> web_apply|stop

. /koolshare/scripts/base.sh
. /koolshare/scripts/wakeuptvapp_lib.sh

save_normalized_conf() {
    load_conf
    dbus set "wakeuptvapp_target=$TARGET"
    dbus set "wakeuptvapp_package=$PKG"
    dbus set "wakeuptvapp_interval=$INTERVAL"
    dbus set "wakeuptvapp_ping_interval=$PING_INTERVAL"
    dbus set "wakeuptvapp_enable=$ENABLE"
}

# 1. init.d / CLI calls (called synchronously by ks-wan-start.sh).
case "$1" in
    start)
        load_conf
        if [ "$ENABLE" = "1" ]; then
            stop_daemon
            wst_log "系统启动触发：拉起守护进程"
            start_daemon_bg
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
    web_apply)
        save_normalized_conf
        stop_daemon
        if [ "$ENABLE" = "1" ]; then
            wst_log "保存配置并启用服务 (target=$TARGET, pkg=$PKG, ping=${PING_INTERVAL}s, app=${INTERVAL}min)"
            start_daemon_bg
        else
            wst_log "保存配置（未启用）"
        fi
        http_response "saved"
        ;;
    stop)
        dbus set wakeuptvapp_enable="0"
        stop_daemon
        wst_log "服务已手动停止"
        http_response "stopped"
        ;;
    *)
        http_response "invalid_action"
        ;;
esac
