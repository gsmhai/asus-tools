#!/bin/sh
# Uninstall script for wakeuptvapp.

. /koolshare/scripts/base.sh

module="wakeuptvapp"

# Stop daemon cleanly first.
if [ -x "/koolshare/scripts/${module}_config.sh" ]; then
    sh "/koolshare/scripts/${module}_config.sh" stop >/dev/null 2>&1
fi
if [ -f "/tmp/${module}.pid" ]; then
    kill "$(cat "/tmp/${module}.pid")" >/dev/null 2>&1
    rm -f "/tmp/${module}.pid"
fi
for pid in $(ps 2>/dev/null | grep "${module}_daemon.sh" | grep -v grep | awk '{print $1}'); do
    [ -n "$pid" ] && kill "$pid" >/dev/null 2>&1
done

rm -f /koolshare/init.d/*${module}*
rm -f /koolshare/scripts/${module}_*.sh
rm -f /koolshare/scripts/uninstall_${module}.sh
rm -f /koolshare/webs/Module_${module}.asp
rm -f /koolshare/res/icon-${module}.png
rm -f /tmp/${module}.pid
rm -f /tmp/${module}_state
rm -f /tmp/${module}_tv_state
rm -f /tmp/upload/${module}_log.txt

# Remove plugin config keys and software center registration keys.
for key in $(dbus list "${module}_" 2>/dev/null | cut -d '=' -f 1); do
    [ -n "$key" ] && dbus remove "$key" >/dev/null 2>&1
done
for field in name title description version install md5; do
    dbus remove "softcenter_module_${module}_${field}" >/dev/null 2>&1
done

exit 0
