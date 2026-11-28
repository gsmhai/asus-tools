#!/bin/sh
# Shared helpers for WakeUpTvApp. Sourced by config/daemon/status scripts.
# IMPORTANT: Do NOT name any function `echo_date` because /koolshare/scripts/base.sh
# defines `alias echo_date=...`, which causes a syntax error in BusyBox ash!

LOG_FILE="/tmp/upload/wakeuptvapp_log.txt"
PID_FILE="/tmp/wakeuptvapp.pid"
DAEMON_SCRIPT="/koolshare/scripts/wakeuptvapp_daemon.sh"
ADB_HOME="/koolshare/configs/wakeuptvapp"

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
    mkdir -p /tmp/upload
    echo "[$(TZ=UTC-8 date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"
    trim_log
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
    local t p i pi e v
    t=$(sanitize_target "$(dbus get wakeuptvapp_target)")
    p=$(sanitize_pkg "$(dbus get wakeuptvapp_package)")
    i=$(sanitize_num "$(dbus get wakeuptvapp_interval)")
    pi=$(sanitize_num "$(dbus get wakeuptvapp_ping_interval)")
    e=$(sanitize_num "$(dbus get wakeuptvapp_enable)")
    v=$(dbus get softcenter_module_wakeuptvapp_version | tr -d '\r\n ')

    TARGET="${t:-192.168.50.10:5555}"
    PKG="${p:-com.example.tv}"
    INTERVAL="${i:-3}"
    PING_INTERVAL="${pi:-30}"
    ENABLE="${e:-0}"
    VERSION="${v:-}"

    [ "$INTERVAL" -lt 1 ] 2>/dev/null && INTERVAL=1
    [ "$INTERVAL" -gt 1440 ] 2>/dev/null && INTERVAL=1440
    [ "$PING_INTERVAL" -lt 5 ] 2>/dev/null && PING_INTERVAL=5
    [ "$PING_INTERVAL" -gt 3600 ] 2>/dev/null && PING_INTERVAL=3600
    [ "$ENABLE" != "1" ] && ENABLE="0"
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
    if [ -f "$PID_FILE" ]; then
        pid=$(sanitize_num "$(cat "$PID_FILE" 2>/dev/null)")
        if [ -n "$pid" ] && kill -0 "$pid" >/dev/null 2>&1; then
            if [ ! -r "/proc/$pid/cmdline" ] || tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q "wakeuptvapp_daemon"; then
                return 0
            fi
        fi
    fi
    return 1
}

stop_daemon() {
    local pid
    if [ -f "$PID_FILE" ]; then
        pid=$(sanitize_num "$(cat "$PID_FILE" 2>/dev/null)")
        [ -n "$pid" ] && kill "$pid" >/dev/null 2>&1
        rm -f "$PID_FILE"
    fi
    for pid in $(ps 2>/dev/null | grep "wakeuptvapp_daemon.sh" | grep -v grep | awk '{print $1}'); do
        [ -n "$pid" ] && [ "$pid" != "$$" ] && kill "$pid" >/dev/null 2>&1
    done
}

start_daemon_bg() {
    mkdir -p /tmp/upload
    if [ -x /koolshare/bin/start-stop-daemon ]; then
        /koolshare/bin/start-stop-daemon -S -b -m -p "$PID_FILE" -x /bin/sh -- "$DAEMON_SCRIPT" run >/dev/null 2>&1
    else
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
    wst_log "adb connect $dev => $(printf '%s' "$out" | tr '\n' ' ')"

    # If the adb server crashed or was started earlier with stale env, restart cleanly once.
    if echo "$out" | grep -Eq "protocol fault|cannot connect to daemon|daemon still not running"; then
        dump_adb_server_log
        wst_log "检测到 adb server 异常断开，重启 adb server 后重试一次..."
        "$adb_bin" kill-server </dev/null >/dev/null 2>&1
        killall adb >/dev/null 2>&1 || true
        rm -f /tmp/adb.0.log /tmp/adb.*.log 2>/dev/null
        sleep 1
        out=$("$adb_bin" connect "$dev" </dev/null 2>&1 | tr -d '\r')
        wst_log "adb connect (重试) $dev => $(printf '%s' "$out" | tr '\n' ' ')"
    fi

    if ! echo "$out" | grep -q "connected"; then
        dump_adb_server_log
        return 1
    fi

    dev_line=$("$adb_bin" devices </dev/null 2>&1 | tr -d '\r' | grep "$dev" | head -n 1)
    if [ -n "$dev_line" ]; then
        wst_log "adb devices 匹配 => $dev_line"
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
    setup_adb_env
    out=$("$adb_bin" -s "$dev" shell "pidof $pkg" </dev/null 2>/dev/null | tr -d '\r\n')
    if [ -n "$out" ]; then
        wst_log "pidof $pkg => $out"
        return 0
    fi
    out=$("$adb_bin" -s "$dev" shell "ps -A | grep $pkg | grep -v grep" </dev/null 2>/dev/null | tr -d '\r\n')
    if [ -n "$out" ]; then
        wst_log "ps 匹配 $pkg => 运行中"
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
            wst_log "提示：路由器固件默认不含 adb（架构 $(uname -m)），请放入对应架构静态版 adb 到 /koolshare/bin/adb 并执行 chmod 755 /koolshare/bin/adb"
        fi
        return 1
    fi
    wst_log "adb 就绪: $ADB_PATH ($ADB_DETAIL | HOME=$HOME)"

    adb_connect "$ADB_PATH" "$TARGET"
    conn_rc=$?
    if [ "$conn_rc" -eq 2 ]; then
        return 1
    elif [ "$conn_rc" -ne 0 ]; then
        wst_log "adb 连接 $TARGET 失败（请确认 TV 已开启网络 ADB 调试，且端口为 $(get_port "$TARGET")）"
        return 1
    fi

    if app_running "$ADB_PATH" "$TARGET" "$PKG"; then
        wst_log "$PKG 已在运行（前台或后台），无需拉起"
    else
        wst_log "$PKG 未运行，正在通过 monkey 拉起..."
        launch_out=$("$ADB_PATH" -s "$TARGET" shell "monkey -p $PKG -c android.intent.category.LAUNCHER 1" </dev/null 2>&1 | tr -d '\r' | tr '\n' ' ')
        wst_log "monkey 输出: $launch_out"
        sleep 2
        if app_running "$ADB_PATH" "$TARGET" "$PKG"; then
            wst_log "$PKG 启动成功"
        else
            wst_log "$PKG 启动失败，请检查包名或 TV 端 adb 调试授权弹窗"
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
