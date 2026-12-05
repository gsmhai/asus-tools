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
    # Allow package name or optional explicit component "pkg/activity".
    printf '%s' "$1" | tr -d '\r\n' | sed 's/[^0-9A-Za-z._\/-]//g'
}

sanitize_num() {
    printf '%s' "$1" | tr -d '\r\n' | sed 's/[^0-9]//g'
}

load_conf() {
    local t p act i pi e v a vb le
    t=$(sanitize_target "$(dbus get wakeuptvapp_target)")
    p=$(sanitize_pkg "$(dbus get wakeuptvapp_package)")
    act=$(sanitize_pkg "$(dbus get wakeuptvapp_activity)")
    i=$(sanitize_num "$(dbus get wakeuptvapp_interval)")
    pi=$(sanitize_num "$(dbus get wakeuptvapp_ping_interval)")
    e=$(sanitize_num "$(dbus get wakeuptvapp_enable)")
    v=$(dbus get softcenter_module_wakeuptvapp_version | tr -d '\r\n ')
    a=$(sanitize_num "$(dbus get wakeuptvapp_autostart)")
    vb=$(sanitize_num "$(dbus get wakeuptvapp_verbose)")
    le=$(sanitize_num "$(dbus get wakeuptvapp_log_enabled)")

    TARGET="${t:-192.168.50.10:5555}"
    PKG_RAW="${p:-com.example.tv}"
    case "$PKG_RAW" in
        */*)
            PKG=$(printf '%s' "$PKG_RAW" | cut -d/ -f1)
            if [ -n "$(printf '%s' "$PKG_RAW" | cut -d/ -f2-)" ]; then
                EXPLICIT_COMP="$PKG_RAW"
            else
                EXPLICIT_COMP=""
            fi
            ;;
        *)
            PKG="$PKG_RAW"
            EXPLICIT_COMP=""
            ;;
    esac
    [ -z "$PKG" ] && PKG="com.example.tv"

    # Saved/cached launch component (pkg/activity). Only keep if it belongs to current PKG.
    SAVED_ACTIVITY=""
    if [ -n "$act" ]; then
        case "$act" in
            "${PKG}/"*)
                if [ -n "$(printf '%s' "$act" | cut -d/ -f2-)" ]; then
                    SAVED_ACTIVITY="$act"
                fi
                ;;
            */*)
                # Belongs to a different package; ignore stale entry.
                SAVED_ACTIVITY=""
                ;;
            *)
                # Bare activity class name; attach current package.
                SAVED_ACTIVITY="${PKG}/${act}"
                ;;
        esac
    fi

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

adb_disconnect_quiet() {
    local dev="$1"
    local adb_bin
    [ -z "$dev" ] && return 0
    adb_bin=$(find_adb 2>/dev/null) || return 0
    setup_adb_env
    "$adb_bin" disconnect "$dev" </dev/null >/dev/null 2>&1 || true
}

adb_shell_alive() {
    local adb_bin="$1"
    local dev="$2"
    local out
    ADB_PROBE_ERR=""
    out=$("$adb_bin" -s "$dev" shell "echo __wst_ok__" </dev/null 2>&1 | tr -d '\r' | tr '\n' ' ')
    if echo "$out" | grep -q "__wst_ok__"; then
        return 0
    fi
    ADB_PROBE_ERR="$out"
    if echo "$out" | grep -q "unauthorized"; then
        return 2
    fi
    return 1
}

adb_connect() {
    local adb_bin="$1"
    local dev="$2"
    local out dev_line probe_rc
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
            wst_log "TV ($dev) 当前在 adb 中显示 offline，断开重连..."
            "$adb_bin" disconnect "$dev" </dev/null >/dev/null 2>&1
            sleep 1
            out=$("$adb_bin" connect "$dev" </dev/null 2>&1 | tr -d '\r')
            wst_vlog "adb connect (offline 重连) $dev => $(printf '%s' "$out" | tr '\n' ' ')"
            echo "$out" | grep -q "connected" || return 1
        fi
    fi

    # Verify the TCP transport is actually alive (after TV reboot, adb server may
    # keep a dead socket and report "already connected").
    adb_shell_alive "$adb_bin" "$dev"
    probe_rc=$?
    if [ "$probe_rc" -eq 0 ]; then
        return 0
    elif [ "$probe_rc" -eq 2 ]; then
        wst_log "TV ($dev) 当前为 unauthorized（未授权），请在电视屏幕上勾选【一律允许】并点击允许调试后重试"
        return 2
    fi

    wst_log "检测到 $dev 的 adb 连接已失效 (${ADB_PROBE_ERR:-无响应})，断开并重新建立连接..."
    "$adb_bin" disconnect "$dev" </dev/null >/dev/null 2>&1
    sleep 1
    out=$("$adb_bin" connect "$dev" </dev/null 2>&1 | tr -d '\r')
    wst_vlog "adb connect (失效重连) $dev => $(printf '%s' "$out" | tr '\n' ' ')"
    echo "$out" | grep -q "connected" || return 1

    adb_shell_alive "$adb_bin" "$dev"
    probe_rc=$?
    if [ "$probe_rc" -eq 0 ]; then
        return 0
    elif [ "$probe_rc" -eq 2 ]; then
        wst_log "TV ($dev) 当前为 unauthorized（未授权），请在电视屏幕上勾选【一律允许】并点击允许调试后重试"
        return 2
    fi
    wst_log "adb 重连 $dev 后 shell 仍无响应 (${ADB_PROBE_ERR:-无响应})"
    return 1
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

# Emit additional auto-discovered Activity components (one per line) for any package
# via Android intent resolvers and dumpsys package, excluding disabledComponents and
# any components already tried in the fast-path phase.
resolve_fallback_candidates() {
    local adb_bin="$1"
    local dev="$2"
    local pkg="$3"
    local skip_list="$4"
    local raw_list dump_txt disabled_list c

    # 1. Standard Android intent resolvers (with -a android.intent.action.MAIN)
    raw_list=""
    for c in \
        "$("$adb_bin" -s "$dev" shell "cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER $pkg" </dev/null 2>/dev/null | tr -d '\r' | grep -F "$pkg/" | tail -n 1 | awk '{print $1}')" \
        "$("$adb_bin" -s "$dev" shell "cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER $pkg" </dev/null 2>/dev/null | tr -d '\r' | grep -F "$pkg/" | tail -n 1 | awk '{print $1}')" \
        "$("$adb_bin" -s "$dev" shell "cmd package resolve-activity --brief -a android.intent.action.MAIN $pkg" </dev/null 2>/dev/null | tr -d '\r' | grep -F "$pkg/" | tail -n 1 | awk '{print $1}')"; do
        [ -n "$c" ] && raw_list="${raw_list}${c}
"
    done

    # 2. Parse dumpsys package: collect disabledComponents and all declared Activities.
    dump_txt=$("$adb_bin" -s "$dev" shell "dumpsys package $pkg" </dev/null 2>/dev/null | tr -d '\r')
    disabled_list=$(printf '%s\n' "$dump_txt" | awk '/disabledComponents:/{f=1; next} f && /:/{f=0; next} f && /^[ \t]+[A-Za-z0-9_.$]+$/{print $1}' | tr '\n' ' ')

    # Prioritize MainActivity / Splash / Launch / Home activities, then Activity Resolver Table, then all *Activity*
    raw_list="${raw_list}$(printf '%s\n' "$dump_txt" | grep -Eo "${pkg}/[A-Za-z0-9_.$]*MainActivity[A-Za-z0-9_.$]*")
"
    raw_list="${raw_list}$(printf '%s\n' "$dump_txt" | grep -Eo "${pkg}/[A-Za-z0-9_.$]*(Splash|Launch|Home|Start)Activity[A-Za-z0-9_.$]*")
"
    raw_list="${raw_list}$(printf '%s\n' "$dump_txt" | awk '/Activity Resolver Table:/{f=1} /Receiver Resolver Table:|Service Resolver Table:|Registered ContentProviders:|Domain verification status:/{f=0} f' | grep -Eo "${pkg}/[A-Za-z0-9_.$]+")
"
    raw_list="${raw_list}$(printf '%s\n' "$dump_txt" | grep -Eo "${pkg}/[A-Za-z0-9_.$]*Activity[A-Za-z0-9_.$]*")
"

    # Filter out disabled or already-tried components and deduplicate while preserving priority order.
    printf '%s\n' "$raw_list" | awk -v pkg="$pkg" -v dis="$disabled_list" -v skips="$skip_list" '
        function mark_seen(c,   idx, cls, full) {
            if (c == "") return
            seen[c] = 1
            idx = index(c, "/")
            if (idx > 0) {
                cls = substr(c, idx + 1)
                if (substr(cls, 1, 1) == ".") full = pkg cls
                else full = cls
                seen[pkg "/" full] = 1
            }
        }
        BEGIN {
            n = split(dis, arr, " ")
            for (i = 1; i <= n; i++) {
                if (arr[i] != "") disabled[arr[i]] = 1
            }
            m = split(skips, sarr, " ")
            for (i = 1; i <= m; i++) {
                mark_seen(sarr[i])
            }
        }
        $0 == "" { next }
        {
            comp = $0
            sub(/^[ \t]+/, "", comp)
            sub(/[ \t]+$/, "", comp)
            if (index(comp, "/") == 0) next
            cls = substr(comp, index(comp, "/") + 1)
            if (substr(cls, 1, 1) == ".") full = pkg cls
            else full = cls
            if (disabled[full] || disabled[comp]) next
            norm = pkg "/" full
            if (seen[comp] || seen[norm]) next
            seen[comp] = 1
            seen[norm] = 1
            print comp
        }
    '
}

try_am_start() {
    local adb_bin="$1"
    local dev="$2"
    local comp="$3"
    local rc
    wst_vlog "尝试启动组件: am start -n $comp"
    LAUNCH_OUT=$("$adb_bin" -s "$dev" shell "am start -n $comp" </dev/null 2>&1 | tr -d '\r' | tr '\n' ' ')
    rc=$?
    wst_vlog "am start ($comp) 输出: $LAUNCH_OUT"
    if [ "$rc" -eq 0 ] && ! echo "$LAUNCH_OUT" | grep -Eq "Error:|Exception|does not exist|Permission Denial|unable to resolve"; then
        return 0
    fi
    return 1
}

# Launch PKG using priority order (cached -> explicit -> MainActivity -> auto-discovery -> monkey).
# Assumes load_conf, setup_adb_env, probe_adb, adb_connect, and boot_completed checks have succeeded.
launch_app_now() {
    local pm_path fast_list candidates comp tried_comp main_comp am_ok pkg_hint last_am_err launch_rc

    # Check if the package is actually installed on the TV before launching.
    pm_path=$("$ADB_PATH" -s "$TARGET" shell "pm path $PKG" </dev/null 2>&1 | tr -d '\r' | tr '\n' ' ')
    if ! echo "$pm_path" | grep -q "package:"; then
        pkg_hint=$("$ADB_PATH" -s "$TARGET" shell "pm list packages" </dev/null 2>/dev/null | tr -d '\r' | grep -i "$(printf '%s' "$PKG" | awk -F. '{print $(NF>1?2:1)}')" | head -n 5 | tr '\n' ' ')
        wst_log "TV 上未找到已安装的包 $PKG（pm path: ${pm_path:-无}；相近包名: ${pkg_hint:-无}）"
        save_app_state "launch_fail" "" 0
        return 1
    fi

    wst_vlog "准备按优先级拉起 $PKG"
    tried_comp=""
    LAUNCH_OUT=""
    last_am_err=""
    am_ok=0
    main_comp="${PKG}/${PKG}.MainActivity"

    # Fast-path priority (no dumpsys/resolve-activity needed if hit):
    #   1. Saved/cached Activity from wakeuptvapp_activity (auto-populated on save or last success)
    #   2. Explicit "pkg/activity" in wakeuptvapp_package (if not already covered by #1)
    #   3. Conventional "<pkg>/<pkg>.MainActivity" (if not already covered by #1/#2)
    fast_list=""
    [ -n "$SAVED_ACTIVITY" ] && fast_list="$SAVED_ACTIVITY"
    if [ -n "$EXPLICIT_COMP" ] && [ "$EXPLICIT_COMP" != "$SAVED_ACTIVITY" ]; then
        fast_list="${fast_list:+$fast_list }$EXPLICIT_COMP"
    fi
    case " $fast_list " in
        *" $main_comp "*|*" ${PKG}/.MainActivity "*) ;;
        *) fast_list="${fast_list:+$fast_list }$main_comp" ;;
    esac

    for comp in $fast_list; do
        tried_comp="$comp"
        if try_am_start "$ADB_PATH" "$TARGET" "$comp"; then
            am_ok=1
            break
        fi
        last_am_err="${comp} => ${LAUNCH_OUT}"
    done

    # Fallback auto-discovery: resolve-activity & dumpsys package (excluding disabledComponents & fast_list)
    if [ "$am_ok" -ne 1 ]; then
        wst_vlog "优先入口未命中，开始自动遍历探测 $PKG 的其他 Activity 入口..."
        candidates=$(resolve_fallback_candidates "$ADB_PATH" "$TARGET" "$PKG" "$fast_list")
        for comp in $candidates; do
            tried_comp="$comp"
            if try_am_start "$ADB_PATH" "$TARGET" "$comp"; then
                am_ok=1
                break
            fi
            last_am_err="${comp} => ${LAUNCH_OUT}"
        done
    fi

    # Last-resort fallback: monkey if every am start candidate failed.
    if [ "$am_ok" -ne 1 ]; then
        wst_vlog "所有 am start 候选均未成功，回退尝试 monkey"
        tried_comp="monkey"
        LAUNCH_OUT=$("$ADB_PATH" -s "$TARGET" shell "monkey -p $PKG -c android.intent.category.LEANBACK_LAUNCHER 1" </dev/null 2>&1 | tr -d '\r' | tr '\n' ' ')
        launch_rc=$?
        if [ "$launch_rc" -ne 0 ] || echo "$LAUNCH_OUT" | grep -Eq "No activities found|monkey aborted|Error|Exception"; then
            LAUNCH_OUT=$("$ADB_PATH" -s "$TARGET" shell "monkey -p $PKG -c android.intent.category.LAUNCHER 1" </dev/null 2>&1 | tr -d '\r' | tr '\n' ' ')
        fi
    fi

    sleep 3
    if app_running "$ADB_PATH" "$TARGET" "$PKG"; then
        # Persist the working Activity component so future launches use it directly.
        if [ "$am_ok" -eq 1 ] && [ -n "$tried_comp" ] && [ "$tried_comp" != "monkey" ]; then
            if [ "$tried_comp" != "$SAVED_ACTIVITY" ]; then
                dbus set "wakeuptvapp_activity=$tried_comp"
                SAVED_ACTIVITY="$tried_comp"
            fi
            wst_log "拉起 $PKG 成功 (PID=${APP_PID:-unknown}, 组件=$tried_comp)"
        else
            wst_log "拉起 $PKG 成功 (PID=${APP_PID:-unknown}${tried_comp:+, 组件=$tried_comp})"
        fi
        save_app_state "woken" "$APP_PID" 1
        return 0
    else
        # If a previously cached Activity failed to launch the process, clear cache so next retry probes cleanly.
        if [ -n "$SAVED_ACTIVITY" ] && [ "$tried_comp" = "$SAVED_ACTIVITY" ]; then
            dbus set "wakeuptvapp_activity="
            SAVED_ACTIVITY=""
        fi
        wst_log "拉起 $PKG 失败：等待 3 秒后仍未检测到进程运行（最后组件=${tried_comp:-无}，am错误: ${last_am_err:-无}，输出: ${LAUNCH_OUT:-无输出}）"
        save_app_state "launch_fail" "" 0
        return 1
    fi
}

ensure_app() {
    local conn_rc boot_done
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
        wst_log "adb 连接 $TARGET 失败（TV 可能尚未启动完网络 ADB，或端口不为 $(get_port "$TARGET")）"
        save_app_state "connect_fail" "" 0
        return 1
    fi

    # Wait until Android finishes booting before trying to launch activities.
    boot_done=$("$ADB_PATH" -s "$TARGET" shell "getprop sys.boot_completed" </dev/null 2>/dev/null | tr -d '\r\n ')
    if [ -n "$boot_done" ] && [ "$boot_done" != "1" ]; then
        wst_log "TV 仍在开机初始化 (sys.boot_completed=$boot_done)，暂缓拉起 $PKG"
        save_app_state "tv_booting" "" 0
        return 1
    fi

    if app_running "$ADB_PATH" "$TARGET" "$PKG"; then
        wst_vlog "$PKG 已在运行（前台或后台，PID=${APP_PID:-unknown}），无需拉起"
        save_app_state "running" "$APP_PID" 0
        return 0
    fi

    launch_app_now
    return $?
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
    wst_log "当前配置: enable=$ENABLE target=$TARGET pkg=$PKG act=${SAVED_ACTIVITY:-自动探测} ping=${PING_INTERVAL}s app=${INTERVAL}min"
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

restart_app() {
    local host conn_rc boot_done old_pid stop_out wait_s rc
    load_conf
    mkdir -p /tmp/upload
    wst_log "==== 手动重启应用开始 target=$TARGET pkg=$PKG ===="

    host=$(get_host "$TARGET")
    if ! ping_tv "$host"; then
        wst_log "TV ping 检测: $host 不通（离线或 IP 不正确），无法重启应用"
        save_app_state "tv_offline" "" 0
        wst_log "==== 手动重启应用结束 ===="
        return 0
    fi
    wst_vlog "TV ping 检测: $host 在线 (${PING_MS:-ok})"

    setup_adb_env
    if ! probe_adb; then
        wst_log "adb 检查失败 [$ADB_STATE]: $ADB_DETAIL"
        save_app_state "adb_error" "" 0
        wst_log "==== 手动重启应用结束 (rc=2) ===="
        return 2
    fi

    adb_connect "$ADB_PATH" "$TARGET"
    conn_rc=$?
    if [ "$conn_rc" -eq 2 ]; then
        save_app_state "unauthorized" "" 0
        wst_log "==== 手动重启应用结束 (rc=1) ===="
        return 1
    elif [ "$conn_rc" -ne 0 ]; then
        wst_log "adb 连接 $TARGET 失败（TV 可能尚未启动完网络 ADB，或端口不为 $(get_port "$TARGET")）"
        save_app_state "connect_fail" "" 0
        wst_log "==== 手动重启应用结束 (rc=1) ===="
        return 1
    fi

    boot_done=$("$ADB_PATH" -s "$TARGET" shell "getprop sys.boot_completed" </dev/null 2>/dev/null | tr -d '\r\n ')
    if [ -n "$boot_done" ] && [ "$boot_done" != "1" ]; then
        wst_log "TV 仍在开机初始化 (sys.boot_completed=$boot_done)，暂缓重启 $PKG"
        save_app_state "tv_booting" "" 0
        wst_log "==== 手动重启应用结束 (rc=1) ===="
        return 1
    fi

    old_pid=""
    if app_running "$ADB_PATH" "$TARGET" "$PKG"; then
        old_pid="$APP_PID"
        wst_log "正在强行停止 $PKG (当前 PID=${old_pid:-unknown})..."
    else
        wst_log "当前未检测到 $PKG 运行，执行 am force-stop 清理后重新拉起..."
    fi

    stop_out=$("$ADB_PATH" -s "$TARGET" shell "am force-stop $PKG" </dev/null 2>&1 | tr -d '\r' | tr '\n' ' ')
    wst_vlog "am force-stop $PKG 输出: ${stop_out:-无}"
    if echo "$stop_out" | grep -Eq "Error:|Exception|Permission Denial"; then
        wst_log "警告：am force-stop $PKG 返回异常输出: $stop_out"
    fi

    # Wait for process exit and Android TV media/surface/lock cleanup (~2s settle, up to 4s if lingering).
    sleep 1
    wait_s=1
    while [ "$wait_s" -lt 4 ] && app_running "$ADB_PATH" "$TARGET" "$PKG"; do
        # If PID already changed, a system/auto-restart mechanism respawned it; break and relaunch foreground.
        if [ -n "$old_pid" ] && [ -n "$APP_PID" ] && [ "$APP_PID" != "$old_pid" ]; then
            break
        fi
        sleep 1
        wait_s=$((wait_s + 1))
    done
    # Ensure at least 2 seconds total pause so MediaCodec / SurfaceFlinger / file locks finish releasing.
    if [ "$wait_s" -lt 2 ]; then
        sleep 1
        wait_s=$((wait_s + 1))
    fi
    wst_vlog "停止完成，已等待 ${wait_s} 秒，开始重新拉起 $PKG"

    launch_app_now
    rc=$?
    wst_log "==== 手动重启应用结束 (rc=$rc) ===="
    return $rc
}
