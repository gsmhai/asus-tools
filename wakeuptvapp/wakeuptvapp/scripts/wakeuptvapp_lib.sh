#!/bin/sh
# Shared helpers for WakeUpTvApp. Sourced by config/daemon/status scripts.
# IMPORTANT: Do NOT name any function `echo_date` because /koolshare/scripts/base.sh
# defines `alias echo_date=...`, which causes a syntax error in BusyBox ash!

LOG_FILE="/tmp/upload/wakeuptvapp_log.txt"
PID_FILE="/tmp/wakeuptvapp.pid"
STATE_FILE="/tmp/wakeuptvapp_state"
TV_STATE_FILE="/tmp/wakeuptvapp_tv_state"
DAEMON_SCRIPT="/koolshare/scripts/wakeuptvapp_daemon.sh"
ADB_HOME="/koolshare/configs/wakeuptvapp"

# Load last runtime App state from /tmp/wakeuptvapp_state (RAM only, pure ASCII).
# Sets APP_STATE_CODE, APP_STATE_TIME, APP_STATE_PID, APP_WAKE_COUNT.
load_app_state() {
    APP_STATE_CODE="idle"
    APP_STATE_TIME=""
    APP_STATE_PID=""
    APP_WAKE_COUNT="0"
    [ -r "$STATE_FILE" ] || return 0
    local line
    line=$(head -n 1 "$STATE_FILE" 2>/dev/null | tr -d '\r\n')
    [ -n "$line" ] || return 0
    APP_STATE_CODE=$(printf '%s' "$line" | awk -F'|' '{print $1}' | sed 's/[^0-9A-Za-z_-]//g')
    APP_STATE_TIME=$(printf '%s' "$line" | awk -F'|' '{print $2}' | sed 's/[^0-9:]//g')
    APP_STATE_PID=$(printf '%s' "$line" | awk -F'|' '{print $3}' | sed 's/[^0-9]//g')
    APP_WAKE_COUNT=$(printf '%s' "$line" | awk -F'|' '{print $4}' | sed 's/[^0-9]//g')
    [ -z "$APP_STATE_CODE" ] && APP_STATE_CODE="idle"
    [ -z "$APP_WAKE_COUNT" ] && APP_WAKE_COUNT="0"
}

# save_app_state <code> [pid] [inc_wake]
save_app_state() {
    local code="$1"
    local pid="$2"
    local inc="${3:-0}"
    local ts count
    load_app_state
    count="${APP_WAKE_COUNT:-0}"
    if [ "$inc" = "1" ]; then
        count=$((count + 1))
    fi
    ts=$(TZ=UTC-8 date '+%H:%M:%S')
    printf '%s|%s|%s|%s\n' "$code" "$ts" "$pid" "$count" > "$STATE_FILE" 2>/dev/null
}

# TV online timestamps (RAM only): first_seen_epoch|last_seen_epoch
# first_seen is set on the offline->online transition and kept until offline;
# last_seen is refreshed on every successful ping, shown only after going offline.
load_tv_state() {
    TV_ONLINE_SINCE=""
    TV_LAST_SEEN=""
    [ -r "$TV_STATE_FILE" ] || return 0
    local line
    line=$(head -n 1 "$TV_STATE_FILE" 2>/dev/null | tr -d '\r\n')
    [ -n "$line" ] || return 0
    TV_ONLINE_SINCE=$(printf '%s' "$line" | awk -F'|' '{print $1}' | sed 's/[^0-9]//g')
    TV_LAST_SEEN=$(printf '%s' "$line" | awk -F'|' '{print $2}' | sed 's/[^0-9]//g')
}

save_tv_state() {
    local first="$1" last="$2"
    printf '%s|%s\n' "$first" "$last" > "$TV_STATE_FILE" 2>/dev/null
}

clear_tv_state() {
    rm -f "$TV_STATE_FILE" 2>/dev/null
}

# Ensure adb stores its RSA keys in writable persistent JFFS storage instead of
# read-only "//.android", and disable mDNS/OpenScreen/libusb/USB/emulator subsystems
# that crash adb 36.x server on older Linux 4.1 router kernels.
setup_adb_env() {
    if mkdir -p "$ADB_HOME/.android" 2>/dev/null; then
        export HOME="$ADB_HOME"
        export ANDROID_SDK_HOME="$ADB_HOME"
        export ANDROID_USER_HOME="$ADB_HOME/.android"
    else
        mkdir -p /tmp/wakeuptvapp_home/.android 2>/dev/null
        export HOME="/tmp/wakeuptvapp_home"
        export ANDROID_SDK_HOME="/tmp/wakeuptvapp_home"
        export ANDROID_USER_HOME="/tmp/wakeuptvapp_home/.android"
    fi
    export TMPDIR="/tmp"
    export ADB_MDNS=0
    export ADB_MDNS_OPENSCREEN=0
    export ADB_MDNS_AUTO_CONNECT=""
    export ADB_LIBUSB=0
    export ADB_USB=0
    export ADB_EMU=0
}

dump_adb_server_log() {
    local f tail_out
    for f in /tmp/adb.0.log /tmp/adb.*.log; do
        if [ -s "$f" ]; then
            tail_out=$(tail -n 15 "$f" 2>/dev/null | tr -d '\r' | tr '\n' ' ')
            [ -n "$tail_out" ] && wst_log "adb server 日志 ($f): $tail_out"
            break
        fi
    done
}

trim_log() {
    [ -f "$LOG_FILE" ] || return 0
    local lines
    lines=$(wc -l < "$LOG_FILE" 2>/dev/null)
    if [ -n "$lines" ] && [ "$lines" -gt 300 ] 2>/dev/null; then
        tail -n 200 "$LOG_FILE" > "${LOG_FILE}.tmp" 2>/dev/null && mv -f "${LOG_FILE}.tmp" "$LOG_FILE"
    fi
}

wst_log() {
    # Global 「日志开关」: when off, no log line is written at all.
    [ "${LOG_ENABLED:-1}" = "1" ] || return 0
    mkdir -p /tmp/upload
    echo "[$(TZ=UTC-8 date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"
    trim_log
}

# Verbose-only log: only written when the page's 「详细日志」 checkbox is on.
wst_vlog() {
    [ "${VERBOSE:-0}" = "1" ] || return 0
    wst_log "$@"
}

sanitize_target() {
    printf '%s' "$1" | tr -d '\r\n' | sed 's/[^0-9A-Za-z.:-]//g'
}

sanitize_pkg() {
    printf '%s' "$1" | tr -d '\r\n' | sed 's/[^0-9A-Za-z._-]//g'
}

sanitize_num() {
    printf '%s' "$1" | tr -d '\r\n' | sed 's/[^0-9]//g'
}

load_conf() {
    local t p i pi e v a vb le
    t=$(sanitize_target "$(dbus get wakeuptvapp_target)")
    p=$(sanitize_pkg "$(dbus get wakeuptvapp_package)")
    i=$(sanitize_num "$(dbus get wakeuptvapp_interval)")
    pi=$(sanitize_num "$(dbus get wakeuptvapp_ping_interval)")
    e=$(sanitize_num "$(dbus get wakeuptvapp_enable)")
    v=$(dbus get softcenter_module_wakeuptvapp_version | tr -d '\r\n ')
    a=$(sanitize_num "$(dbus get wakeuptvapp_autostart)")
    vb=$(sanitize_num "$(dbus get wakeuptvapp_verbose)")
    le=$(sanitize_num "$(dbus get wakeuptvapp_log_enabled)")

    TARGET="${t:-192.168.50.10:5555}"
    PKG="${p:-com.example.tv}"
    INTERVAL="${i:-3}"
    PING_INTERVAL="${pi:-30}"
    ENABLE="${e:-0}"
    VERSION="${v:-}"
    AUTOSTART="${a:-1}"
    VERBOSE="${vb:-0}"
    LOG_ENABLED="${le:-1}"

    [ "$INTERVAL" -lt 1 ] 2>/dev/null && INTERVAL=1
    [ "$INTERVAL" -gt 1440 ] 2>/dev/null && INTERVAL=1440
    [ "$PING_INTERVAL" -lt 5 ] 2>/dev/null && PING_INTERVAL=5
    [ "$PING_INTERVAL" -gt 3600 ] 2>/dev/null && PING_INTERVAL=3600
    [ "$ENABLE" != "1" ] && ENABLE="0"
    [ "$AUTOSTART" != "1" ] && AUTOSTART="0"
    [ "$VERBOSE" != "1" ] && VERBOSE="0"
    [ "$LOG_ENABLED" != "1" ] && LOG_ENABLED="0"
}

find_adb() {
    if [ -x /koolshare/bin/adb ]; then
        echo /koolshare/bin/adb
        return 0
    fi
    # Scan PATH directly without command/which (may be absent in BusyBox).
    local old_ifs dir
    old_ifs="$IFS"
    IFS=:
    for dir in $PATH /opt/bin /usr/bin; do
        if [ -n "$dir" ] && [ -x "$dir/adb" ]; then
            IFS="$old_ifs"
            echo "$dir/adb"
            return 0
        fi
    done
    IFS="$old_ifs"
    return 1
}

# Sets ADB_STATE (ok|bad|missing), ADB_PATH, ADB_DETAIL.
probe_adb() {
    ADB_STATE="missing"
    ADB_PATH=""
    ADB_DETAIL=""
    local bin ver_out
    bin=$(find_adb 2>/dev/null)
    if [ -z "$bin" ]; then
        ADB_STATE="missing"
        ADB_DETAIL="未在 /koolshare/bin/adb 或 PATH 中找到 adb 可执行文件"
        return 1
    fi
    ADB_PATH="$bin"
    setup_adb_env
    ver_out=$("$bin" version </dev/null 2>&1 | head -n 1 | tr -d '\r\n')
    if [ "$?" -eq 0 ] && [ -n "$ver_out" ]; then
        ADB_STATE="ok"
        ADB_DETAIL="$ver_out"
        return 0
    else
        ADB_STATE="bad"
        ADB_DETAIL="发现 $bin 但无法运行（可能是架构或依赖库不兼容）: ${ver_out:-exit_nonzero}"
        return 2
    fi
}

get_host() {
    echo "$1" | cut -d: -f1
}

get_port() {
    echo "$1" | awk -F: '{print (NF>1 && $2!="" ? $2 : "5555")}'
}

daemon_running() {
    local pid
    DAEMON_PID=""
    if [ -f "$PID_FILE" ]; then
        pid=$(sanitize_num "$(cat "$PID_FILE" 2>/dev/null)")
        if [ -n "$pid" ] && kill -0 "$pid" >/dev/null 2>&1; then
            if [ ! -r "/proc/$pid/cmdline" ] || tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q "wakeuptvapp_daemon"; then
                DAEMON_PID="$pid"
                return 0
            fi
        fi
    fi
    # Fallback scan in case PID file is missing/stale while daemon is alive.
    pid=$(ps 2>/dev/null | grep "wakeuptvapp_daemon.sh" | grep -v grep | awk '{print $1}' | head -n 1)
    pid=$(sanitize_num "$pid")
    if [ -n "$pid" ] && [ "$pid" != "$$" ] && kill -0 "$pid" >/dev/null 2>&1; then
        DAEMON_PID="$pid"
        echo "$pid" > "$PID_FILE" 2>/dev/null
        return 0
    fi
    return 1
}

stop_daemon() {
    local pid i
    if [ -f "$PID_FILE" ]; then
        pid=$(sanitize_num "$(cat "$PID_FILE" 2>/dev/null)")
        if [ -n "$pid" ] && [ "$pid" != "$$" ]; then
            kill "$pid" >/dev/null 2>&1
            i=0
            while [ "$i" -lt 10 ] && kill -0 "$pid" >/dev/null 2>&1; do
                i=$((i + 1))
                sleep 1 2>/dev/null || break
                break
            done
            kill -9 "$pid" >/dev/null 2>&1
        fi
        rm -f "$PID_FILE"
    fi
    for pid in $(ps 2>/dev/null | grep "wakeuptvapp_daemon.sh" | grep -v grep | awk '{print $1}'); do
        if [ -n "$pid" ] && [ "$pid" != "$$" ]; then
            kill "$pid" >/dev/null 2>&1
            kill -9 "$pid" >/dev/null 2>&1
        fi
    done
    save_app_state "stopped" "" 0
}

start_daemon_bg() {
    mkdir -p /tmp/upload
    # IMPORTANT: Use -a (--startas), NOT -x (--exec), with /bin/sh!
    # Debian start-stop-daemon 1.9.18 with -x /bin/sh sees existing /bin/sh processes
    # (including this config script itself) and silently refuses to start the daemon.
    if [ -x /koolshare/bin/start-stop-daemon ]; then
        /koolshare/bin/start-stop-daemon -S -q -b -m -p "$PID_FILE" -a /bin/sh -- "$DAEMON_SCRIPT" run >/dev/null 2>&1
    fi
    if ! daemon_running; then
        /bin/sh "$DAEMON_SCRIPT" run </dev/null >/dev/null 2>&1 &
        echo "$!" > "$PID_FILE"
    fi
}

# Sets PING_MS (e.g. "2.3ms" or "") and returns 0 if ping succeeds.
ping_tv() {
    local host="$1"
    local out rc
    PING_MS=""
    [ -z "$host" ] && return 1
    out=$(ping -c 1 -W 1 "$host" </dev/null 2>&1)
    rc=$?
    if [ "$rc" -eq 0 ]; then
        PING_MS=$(printf '%s' "$out" | sed -n 's/.*time=\([0-9.]*\)[ ]*ms.*/\1ms/p' | head -n 1)
        return 0
    fi
    return 1
}

device_online() {
    local host="$1"
    ping_tv "$host"
}

adb_connect() {
    local adb_bin="$1"
    local dev="$2"
    local out dev_line
    setup_adb_env
    out=$("$adb_bin" connect "$dev" </dev/null 2>&1 | tr -d '\r')
    wst_vlog "adb connect $dev => $(printf '%s' "$out" | tr '\n' ' ')"

    # If the adb server crashed or was started earlier with stale env, restart cleanly once.
    if echo "$out" | grep -Eq "protocol fault|cannot connect to daemon|daemon still not running"; then
        dump_adb_server_log
        wst_log "检测到 adb server 异常断开，重启 adb server 后重试一次..."
        "$adb_bin" kill-server </dev/null >/dev/null 2>&1
        killall adb >/dev/null 2>&1 || true
        rm -f /tmp/adb.0.log /tmp/adb.*.log 2>/dev/null
        sleep 1
        out=$("$adb_bin" connect "$dev" </dev/null 2>&1 | tr -d '\r')
        wst_vlog "adb connect (重试) $dev => $(printf '%s' "$out" | tr '\n' ' ')"
    fi

    if ! echo "$out" | grep -q "connected"; then
        dump_adb_server_log
        return 1
    fi

    dev_line=$("$adb_bin" devices </dev/null 2>&1 | tr -d '\r' | grep "$dev" | head -n 1)
    if [ -n "$dev_line" ]; then
        wst_vlog "adb devices 匹配 => $dev_line"
        if echo "$dev_line" | grep -q "unauthorized"; then
            wst_log "TV ($dev) 当前为 unauthorized（未授权），请在电视屏幕上勾选【一律允许】并点击允许调试后重试（密钥目录: $ANDROID_USER_HOME）"
            return 2
        fi
        if echo "$dev_line" | grep -q "offline"; then
            wst_log "TV ($dev) 当前在 adb 中显示 offline，尝试重新连接..."
            "$adb_bin" disconnect "$dev" </dev/null >/dev/null 2>&1
            return 1
        fi
    fi
    return 0
}

app_running() {
    local adb_bin="$1"
    local dev="$2"
    local pkg="$3"
    local out
    APP_PID=""
    setup_adb_env
    out=$("$adb_bin" -s "$dev" shell "pidof $pkg" </dev/null 2>/dev/null | tr -d '\r\n')
    if [ -n "$out" ]; then
        APP_PID=$(printf '%s' "$out" | awk '{print $1}' | sed 's/[^0-9]//g')
        wst_vlog "pidof $pkg => $out"
        return 0
    fi
    out=$("$adb_bin" -s "$dev" shell "ps -A | grep $pkg | grep -v grep" </dev/null 2>/dev/null | tr -d '\r\n')
    if [ -n "$out" ]; then
        APP_PID=$(printf '%s' "$out" | awk '{print $2}' | sed 's/[^0-9]//g')
        wst_vlog "ps 匹配 $pkg => 运行中 (PID=${APP_PID:-unknown})"
        return 0
    fi
    return 1
}

ensure_app() {
    local conn_rc launch_out
    load_conf
    setup_adb_env
    if ! probe_adb; then
        wst_log "adb 检查失败 [$ADB_STATE]: $ADB_DETAIL"
        if [ "$ADB_STATE" = "missing" ]; then
            wst_log "提示：未找到 adb（路由器架构 $(uname -m)），请将兼容静态版 adb 放到 /koolshare/bin/adb 并执行 chmod 755 /koolshare/bin/adb"
        fi
        save_app_state "adb_error" "" 0
        return 2
    fi
    wst_vlog "adb 就绪: $ADB_PATH ($ADB_DETAIL | HOME=$HOME)"

    adb_connect "$ADB_PATH" "$TARGET"
    conn_rc=$?
    if [ "$conn_rc" -eq 2 ]; then
        save_app_state "unauthorized" "" 0
        return 1
    elif [ "$conn_rc" -ne 0 ]; then
        wst_log "adb 连接 $TARGET 失败（请确认 TV 已开启网络 ADB 调试，且端口为 $(get_port "$TARGET")）"
        save_app_state "connect_fail" "" 0
        return 1
    fi

    if app_running "$ADB_PATH" "$TARGET" "$PKG"; then
        wst_vlog "$PKG 已在运行（前台或后台，PID=${APP_PID:-unknown}），无需拉起"
        save_app_state "running" "$APP_PID" 0
    else
        wst_vlog "未检测到 $PKG 进程运行，准备拉起"
        wst_vlog "执行拉起命令: monkey -p $PKG -c android.intent.category.LAUNCHER 1"
        launch_out=$("$ADB_PATH" -s "$TARGET" shell "monkey -p $PKG -c android.intent.category.LAUNCHER 1" </dev/null 2>&1 | tr -d '\r' | tr '\n' ' ')
        wst_vlog "monkey 输出: $launch_out"
        sleep 2
        if app_running "$ADB_PATH" "$TARGET" "$PKG"; then
            wst_log "拉起 $PKG 成功 (PID=${APP_PID:-unknown})，进程已在运行"
            save_app_state "woken" "$APP_PID" 1
        else
            wst_log "拉起 $PKG 失败：等待 2 秒后仍未检测到进程运行"
            wst_vlog "拉起失败细节: monkey 输出=$launch_out；请检查包名是否正确、TV 端 adb 调试授权弹窗是否已允许"
            save_app_state "launch_fail" "" 0
            return 1
        fi
    fi
    return 0
}

write_env_diag() {
    local host port model
    load_conf
    host=$(get_host "$TARGET")
    port=$(get_port "$TARGET")
    model=$(nvram get odmpid 2>/dev/null)
    [ -z "$model" ] && model=$(nvram get productid 2>/dev/null)
    wst_log "==== 环境自检 ===="
    wst_log "路由器: model=${model:-unknown} arch=$(uname -m) kernel=$(uname -r) 插件版本=${VERSION:-unknown}"
    wst_log "当前配置: enable=$ENABLE target=$TARGET pkg=$PKG ping=${PING_INTERVAL}s app=${INTERVAL}min"
    if probe_adb; then
        wst_log "adb 状态: 可用 ($ADB_PATH | $ADB_DETAIL)"
    else
        wst_log "adb 状态: $ADB_STATE ($ADB_DETAIL)"
    fi
    if ping_tv "$host"; then
        wst_log "TV ping 检测: $host 在线 (${PING_MS:-ok})"
    else
        wst_log "TV ping 检测: $host 离线（无响应）"
    fi
}

check_once() {
    load_conf
    mkdir -p /tmp/upload
    wst_log "==== 手动检测开始 target=$TARGET pkg=$PKG ===="

    local host rc
    host=$(get_host "$TARGET")

    if ! ping_tv "$host"; then
        wst_log "TV ping 检测: $host 不通（离线或 IP 不正确），跳过 adb 检测"
        save_app_state "tv_offline" "" 0
        if ! probe_adb; then
            wst_log "补充诊断 - adb 状态: $ADB_STATE ($ADB_DETAIL)"
        fi
        wst_log "==== 手动检测结束 ===="
        return 0
    fi
    wst_log "TV ping 检测: $host 在线 (${PING_MS:-ok})"

    ensure_app
    rc=$?
    wst_log "==== 手动检测结束 (rc=$rc) ===="
    return $rc
}
