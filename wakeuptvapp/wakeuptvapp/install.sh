#!/bin/sh
# Install script for wakeuptvapp (KoolShare / KoolCenter 1.5 API).

. /koolshare/scripts/base.sh

DIR=$(CDPATH='' cd "$(dirname "$0")" && pwd)
module="wakeuptvapp"
TITLE="唤醒电视APP"
DESCR="检测Android TV上APP并启动拉起"

log_msg() {
    echo "【$(TZ=UTC-8 date '+%Y年%m月%d日 %H:%M:%S')】: $*"
}

platform_test() {
    local LINUX_VER
    LINUX_VER=$(uname -r | awk -F"." '{print $1$2}')
    if [ -d "/koolshare" ] && [ -f "/usr/bin/skipd" ] && [ -n "$LINUX_VER" ] && [ "$LINUX_VER" -ge 41 ] 2>/dev/null; then
        log_msg "检测到兼容的 KoolShare/KoolCenter 固件环境（内核 $(uname -r)，架构 $(uname -m)），开始安装 ${TITLE}..."
    else
        log_msg "本插件适用于【koolshare 梅林改/官改 hnd/axhnd/axhnd.675x】等 4.1+ 内核平台！"
        log_msg "当前固件平台不符合要求，退出安装！"
        exit 1
    fi
}

install_now() {
    local PLVER OLD_ENABLE
    PLVER=$(tr -d '\r\n ' < "$DIR/version" 2>/dev/null)
    [ -z "$PLVER" ] && PLVER="1.0.2"

    # Stop any running daemon and stale adb server before replacing files on upgrade.
    OLD_ENABLE=$(dbus get "${module}_enable")
    if [ -x "/koolshare/scripts/${module}_config.sh" ]; then
        log_msg "停止旧版本 ${TITLE} 守护进程..."
        sh "/koolshare/scripts/${module}_config.sh" stop >/dev/null 2>&1
    elif [ -f "/tmp/${module}.pid" ]; then
        kill "$(cat "/tmp/${module}.pid")" >/dev/null 2>&1
        rm -f "/tmp/${module}.pid"
    fi
    killall adb >/dev/null 2>&1 || true

    log_msg "安装插件文件到 /koolshare ..."
    mkdir -p /koolshare/scripts /koolshare/webs /koolshare/res /koolshare/init.d /koolshare/configs/wakeuptvapp/.android /tmp/upload
    cp -rf "$DIR/scripts/"*.sh /koolshare/scripts/
    cp -rf "$DIR/webs/Module_${module}.asp" /koolshare/webs/
    cp -rf "$DIR/res/icon-${module}.png" /koolshare/res/
    cp -rf "$DIR/uninstall.sh" "/koolshare/scripts/uninstall_${module}.sh"
    chmod 755 /koolshare/scripts/${module}_*.sh "/koolshare/scripts/uninstall_${module}.sh"

    # Bundled adb binary (baked into the package via bin-<platform>/).
    # Use -f, not -x: the archive may not carry executable bits from Windows.
    if [ -f "$DIR/bin/adb" ]; then
        mkdir -p /koolshare/bin
        cp -f "$DIR/bin/adb" /koolshare/bin/adb
        chmod 755 /koolshare/bin/adb
        log_msg "已安装内置 adb 到 /koolshare/bin/adb (架构 $(uname -m))"
    else
        log_msg "警告：包内未找到 adb，请手动放置兼容架构的 adb 到 /koolshare/bin/adb"
    fi

    # Register autostart symlink to config script (handles start/stop/restart asynchronously).
    rm -f /koolshare/init.d/*${module}*
    ln -sf "/koolshare/scripts/${module}_config.sh" "/koolshare/init.d/S95${module}.sh"

    # Preserve user settings on upgrade; only seed missing keys.
    log_msg "写入插件默认参数..."
    [ -z "$(dbus get ${module}_target)" ] && dbus set ${module}_target="192.168.50.10:5555"
    [ -z "$(dbus get ${module}_package)" ] && dbus set ${module}_package="com.example.tv"
    [ -z "$(dbus get ${module}_interval)" ] && dbus set ${module}_interval="3"
    [ -z "$(dbus get ${module}_ping_interval)" ] && dbus set ${module}_ping_interval="30"
    [ -z "$(dbus get ${module}_enable)" ] && dbus set ${module}_enable="0"
    [ -z "$(dbus get ${module}_autostart)" ] && dbus set ${module}_autostart="1"
    [ -z "$(dbus get ${module}_verbose)" ] && dbus set ${module}_verbose="0"
    [ -z "$(dbus get ${module}_log_enabled)" ] && dbus set ${module}_log_enabled="1"

    dbus set "${module}_version=${PLVER}"
    dbus set "softcenter_module_${module}_name=${module}"
    dbus set "softcenter_module_${module}_title=${TITLE}"
    dbus set "softcenter_module_${module}_description=${DESCR}"
    dbus set "softcenter_module_${module}_version=${PLVER}"
    dbus set "softcenter_module_${module}_install=1"

    # Write an initial install diagnostic line to the plugin log.
    {
        echo "[$(TZ=UTC-8 date '+%Y-%m-%d %H:%M:%S')] ==== 插件安装完成 v${PLVER} ===="
        echo "[$(TZ=UTC-8 date '+%Y-%m-%d %H:%M:%S')] 路由器环境: model=$(nvram get odmpid || nvram get productid) arch=$(uname -m) kernel=$(uname -r)"
    } >> /tmp/upload/wakeuptvapp_log.txt

    # Restart daemon cleanly if it was enabled before an upgrade.
    if [ "$OLD_ENABLE" = "1" ]; then
        log_msg "检测到升级前已开启，重新启动 ${TITLE} 守护进程..."
        sh "/koolshare/scripts/${module}_config.sh" start >/dev/null 2>&1
    fi

    log_msg "${TITLE} (${PLVER}) 安装完毕！"
    exit 0
}

platform_test
install_now
