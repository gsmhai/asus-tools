<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta http-equiv="X-UA-Compatible" content="IE=Edge">
<meta http-equiv="Pragma" content="no-cache">
<meta http-equiv="Expires" content="-1">
<link rel="shortcut icon" href="/images/favicon.png">
<link rel="icon" href="/images/favicon.png">
<title>软件中心 - 唤醒电视APP</title>
<link rel="stylesheet" href="/index_style.css">
<link rel="stylesheet" href="/form_style.css">
<link rel="stylesheet" href="/res/softcenter.css">
<script src="/js/jquery.js"></script>
<script src="/state.js"></script>
<script src="/general.js"></script>
<script src="/popup.js"></script>
<script src="/help.js"></script>
<script src="/res/softcenter.js"></script>
<style>
#wakeuptvapp-panel .wst-heading {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    margin: 8px 6px 0;
}
#wakeuptvapp-panel .wst-heading .formfonttitle { margin: 0; }
#wakeuptvapp-panel .wst-ver { font-size: 12px; font-weight: normal; opacity: 0.85; margin-left: 8px; }
#wakeuptvapp-panel .wst-back img { display: block; width: 42px; height: auto; cursor: pointer; }
#wakeuptvapp-panel .wst-rule { clear: both; margin: 12px 0 12px 5px !important; }
#wakeuptvapp-panel .wst-note-box { margin: 0 10px 10px; padding-left: 1.5em; font-size: 12px; line-height: 1.8; }
#wakeuptvapp-panel .FormTable th { width: 170px; }
#wakeuptvapp-panel .wst-input { width: 250px; }
#wakeuptvapp-panel .wst-hint { font-size: 12px; opacity: 0.8; margin-left: 8px; }
#wakeuptvapp-panel .wst-actions { margin: 14px 0 10px; text-align: center; }
#wakeuptvapp-panel .wst-actions .ks_btn { width: auto; min-width: 88px; padding: 0 14px; margin: 0 4px; }
#wakeuptvapp-panel .wst-log-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    margin: 10px 2px 6px;
}
#wakeuptvapp-panel .wst-log-title { font-size: 13px; font-weight: bold; }
#wakeuptvapp-panel .wst-autorefresh { font-size: 12px; cursor: pointer; user-select: none; }
#wakeuptvapp-panel .wst-log-opts { display: inline-flex; align-items: center; gap: 16px; }
#wakeuptvapp-panel #wst-log {
    box-sizing: border-box;
    display: block;
    width: 100%;
    height: 240px;
    font-family: monospace;
    font-size: 12px;
    line-height: 1.5;
    resize: vertical;
}
#app[skin=TS] #wakeuptvapp-panel #wst-log { border-color: #d0982c; }

/* Self-contained toggle switch */
#wakeuptvapp-panel .wst-switch-wrap {
    display: inline-flex;
    align-items: center;
    gap: 10px;
    vertical-align: middle;
}
#wakeuptvapp-panel .wst-switch {
    position: relative;
    display: inline-block;
    width: 46px;
    height: 24px;
    cursor: pointer;
}
#wakeuptvapp-panel .wst-switch input {
    opacity: 0;
    width: 0;
    height: 0;
    position: absolute;
}
#wakeuptvapp-panel .wst-slider {
    position: absolute;
    top: 0;
    left: 0;
    right: 0;
    bottom: 0;
    background: #6c757d;
    border-radius: 24px;
    transition: background-color 0.2s ease;
}
#wakeuptvapp-panel .wst-slider:before {
    content: "";
    position: absolute;
    height: 18px;
    width: 18px;
    left: 3px;
    bottom: 3px;
    background: #ffffff;
    border-radius: 50%;
    transition: transform 0.2s ease;
    box-shadow: 0 1px 3px rgba(0, 0, 0, 0.35);
}
#wakeuptvapp-panel .wst-switch input:checked + .wst-slider {
    background: #2ea44f;
}
#wakeuptvapp-panel .wst-switch input:checked + .wst-slider:before {
    transform: translateX(22px);
}
#wakeuptvapp-panel .wst-switch input:disabled + .wst-slider {
    opacity: 0.55;
    cursor: not-allowed;
}
#wakeuptvapp-panel .wst-msg {
    margin-left: 10px;
    font-size: 12px;
}

.wst-ok { color: #2ea44f; font-weight: bold; }
.wst-warn { color: #f39c12; font-weight: bold; }
.wst-err { color: #e74c3c; font-weight: bold; }
.wst-muted { opacity: 0.85; }
</style>
<script>
var wstReqId = Math.floor(Math.random() * 50000000) + 1;
var wstTimer = null;
var wstInFlight = false;
var wstBusy = false;

function nextId() {
    wstReqId = (wstReqId + 1) % 99999999;
    if (wstReqId < 1) wstReqId = 1;
    return wstReqId;
}

function byId(id) { return document.getElementById(id); }

function epochToClock(epoch) {
    var n = parseInt(epoch, 10);
    if (!n || n < 100000) return "";
    var d = new Date(n * 1000);
    function p2(x) { return (x < 10 ? "0" : "") + x; }
    return p2(d.getHours()) + ":" + p2(d.getMinutes()) + ":" + p2(d.getSeconds());
}

function formatUptime(seconds) {
    var s = parseInt(seconds, 10);
    if (!s || s < 0) return "0小时0分";
    var mins = Math.floor(s / 60);
    var hours = Math.floor(mins / 60);
    return hours + "小时" + (mins % 60) + "分";
}

function menu_hook() {
    tabtitle[tabtitle.length - 1] = ["", "唤醒电视APP"];
    tablink[tablink.length - 1] = ["", "Module_wakeuptvapp.asp"];
}

function unwrapPayload(resp) {
    if (!resp || typeof resp.result !== "string" || !resp.result) return null;
    var p = resp.result.split("@@");
    if (p.length < 9) return null;
    return {
        enable: p[0],
        target: p[1],
        pkg: p[2],
        interval: p[3],
        ping_interval: p[4],
        version: p[5],
        adb: p[6],
        daemon: p[7],
        device: p[8],
        ping_ms: p[9] || "",
        adb_path: p[10] || "",
        daemon_pid: p[11] || "",
        app_code: p[12] || "idle",
        app_time: p[13] || "",
        app_pid: p[14] || "",
        wake_count: p[15] || "0",
        autostart: p[16] || "1",
        verbose: p[17] || "0",
        log_enabled: p[18] || "1",
        tv_first: p[19] || "0",
        tv_last: p[20] || "0",
        saved_activity: p[21] || ""
    };
}

function apiCall(method, params, fields, onDone) {
    $.ajax({
        type: "POST",
        url: "/_api/",
        dataType: "json",
        cache: false,
        timeout: 35000,
        data: JSON.stringify({
            id: nextId(),
            method: method,
            params: params,
            fields: fields || {}
        }),
        success: function(data) {
            onDone(data, null);
        },
        error: function(xhr, textStatus, errorThrown) {
            var detail = "HTTP " + (xhr ? xhr.status : 0) + " " + (textStatus || "error");
            if (errorThrown) detail += " (" + errorThrown + ")";
            if (xhr && xhr.responseText) {
                detail += " | body=" + xhr.responseText.substring(0, 120);
            }
            onDone(null, detail);
        }
    });
}

function loadLog(forceScroll) {
    $.ajax({
        type: "GET",
        url: "/_temp/wakeuptvapp_log.txt",
        dataType: "text",
        cache: false,
        timeout: 10000,
        success: function(text) {
            var content = text || "";
            var box = byId("wst-log");
            var atBottom = forceScroll || (box.scrollHeight - box.scrollTop - box.clientHeight < 40);
            if (box.value !== content) {
                box.value = content;
                if (atBottom) box.scrollTop = box.scrollHeight;
            }
        },
        error: function() {
            var box = byId("wst-log");
            if (!box.value) {
                box.value = "暂无日志（/_temp/wakeuptvapp_log.txt 尚未生成）。";
            }
        }
    });
}

function setBusy(busy) {
    wstBusy = !!busy;
    var ids = ["wst-autostart", "wst-log-enabled", "wst-verbose", "wst-enable", "wst-save", "wst-check", "wst-restart", "wst-refresh", "wst-clear"];
    for (var i = 0; i < ids.length; i++) {
        var el = byId(ids[i]);
        if (el) el.disabled = wstBusy;
    }
}

function setSwitchLabel(enabled, hintText) {
    var txt = byId("wst-enable-text");
    if (!txt) return;
    if (hintText) {
        txt.textContent = hintText;
        txt.className = "SimpleNote wst-muted";
    } else if (enabled) {
        txt.textContent = "已开启";
        txt.className = "SimpleNote wst-ok";
    } else {
        txt.textContent = "已关闭";
        txt.className = "SimpleNote wst-muted";
    }
}

function setAutoLabel(enabled, hintText) {
    var txt = byId("wst-autostart-text");
    if (!txt) return;
    if (hintText) {
        txt.textContent = hintText;
        txt.className = "SimpleNote wst-muted";
    } else if (enabled) {
        txt.textContent = "已开启（重启后自动打开监控）";
        txt.className = "SimpleNote wst-ok";
    } else {
        txt.textContent = "已关闭（重启后不自动打开监控）";
        txt.className = "SimpleNote wst-muted";
    }
}

function setActionMsg(text, cls) {
    var el = byId("wst-msg");
    if (!el) return;
    el.textContent = text || "";
    el.className = "wst-msg " + (cls || "wst-muted");
}

function renderAppState(s) {
    var el = byId("wst-app");
    if (!el) return;
    var suffix = [];
    if (s.app_pid) suffix.push("TV 端 App PID " + s.app_pid);
    if (s.app_time) suffix.push("最后检查 [" + s.app_time + "]");
    var wakes = parseInt(s.wake_count, 10) || 0;
    if (wakes > 0) suffix.push("累计自动拉起 " + wakes + " 次");
    var tail = suffix.length ? "（" + suffix.join(" · ") + "）" : "";

    var text = "等待首次检测…";
    var cls = "SimpleNote wst-muted";
    switch (s.app_code) {
        case "running":
            text = "APP 运行中" + tail;
            cls = "SimpleNote wst-ok";
            break;
        case "woken":
            text = "已自动拉起并在 TV 端运行" + tail;
            cls = "SimpleNote wst-ok";
            break;
        case "tv_offline":
            text = "TV 离线，等待上线" + (s.app_time ? "（" + s.app_time + "）" : "");
            cls = "SimpleNote wst-muted";
            break;
        case "tv_booting":
            text = "TV 正在开机初始化，等待系统就绪…" + (s.app_time ? "（" + s.app_time + "）" : "");
            cls = "SimpleNote wst-warn";
            break;
        case "unauthorized":
            text = "等待电视屏幕点击允许调试（unauthorized）" + (s.app_time ? " · " + s.app_time : "");
            cls = "SimpleNote wst-warn";
            break;
        case "connect_fail":
            text = "adb 连接 TV 失败（请看下方日志）" + (s.app_time ? " · " + s.app_time : "");
            cls = "SimpleNote wst-err";
            break;
        case "launch_fail":
            text = "App 拉起失败（请检查包名或日志）" + (s.app_time ? " · " + s.app_time : "");
            cls = "SimpleNote wst-err";
            break;
        case "adb_error":
            text = "本地 adb 异常，已自动关闭监控（请看日志）" + (s.app_time ? " · " + s.app_time : "");
            cls = "SimpleNote wst-err";
            break;
        case "stopped":
            text = "监控已停止" + (wakes > 0 ? "（累计自动拉起 " + wakes + " 次）" : "");
            cls = "SimpleNote wst-muted";
            break;
        default:
            text = (s.daemon === "running") ? "等待首次检测…" : "监控未启动";
            cls = "SimpleNote wst-muted";
            break;
    }
    el.textContent = text;
    el.className = cls;
}

function renderState(resp, errDetail, fillInputs, forceScroll) {
    var s = unwrapPayload(resp);
    if (!s || typeof s !== "object" || s.enable === undefined) {
        var raw = errDetail || (resp ? JSON.stringify(resp) : "(无响应)");
        byId("wst-state").textContent = "状态读取失败：" + String(raw).substring(0, 160);
        byId("wst-state").className = "SimpleNote wst-err";
        var tvEl0 = byId("wst-tv");
        if (tvEl0) { tvEl0.textContent = "未知"; tvEl0.className = "SimpleNote"; }
        var appEl0 = byId("wst-app");
        if (appEl0) { appEl0.textContent = "未知"; appEl0.className = "SimpleNote"; }
        loadLog(forceScroll);
        return;
    }
    if (s.version) {
        byId("wst-ver").textContent = "v" + s.version;
    }
    if (!wstBusy) {
        var sw = byId("wst-enable");
        if (sw) {
            sw.checked = (s.enable === "1");
            setSwitchLabel(sw.checked, "");
        }
        var asw = byId("wst-autostart");
        if (asw) {
            asw.checked = (s.autostart !== "0");
            setAutoLabel(asw.checked);
        }
        var vb = byId("wst-verbose");
        if (vb) vb.checked = (s.verbose === "1");
        var le = byId("wst-log-enabled");
        if (le) le.checked = (s.log_enabled !== "0");
    }
    if (fillInputs) {
        byId("wst-target").value = s.target || "";
        byId("wst-pkg").value = s.pkg || "";
        byId("wst-ping-interval").value = s.ping_interval || "30";
        byId("wst-interval").value = s.interval || "3";
    }

    var stateEl = byId("wst-state");
    if (s.daemon === "running") {
        stateEl.textContent = "守护运行中" + (s.daemon_pid ? "（路由器 PID " + s.daemon_pid + "）" : "");
        stateEl.className = "SimpleNote wst-ok";
    } else if (s.enable === "1") {
        stateEl.textContent = "异常：开关已开启但守护未运行（请重新拨动开关）";
        stateEl.className = "SimpleNote wst-err";
    } else {
        stateEl.textContent = "已停止";
        stateEl.className = "SimpleNote wst-muted";
    }

    var tvEl = byId("wst-tv");
    if (tvEl) {
        var online = s.device === "online";
        var firstClock = epochToClock(s.tv_first);
        var lastClock = epochToClock(s.tv_last);
        if (online) {
            var text = "电视已开机" + (s.ping_ms ? "（" + s.ping_ms + "）" : "");
            var firstEpoch = parseInt(s.tv_first, 10);
            if (firstEpoch > 100000) {
                var uptime = formatUptime(Math.floor(Date.now() / 1000) - firstEpoch);
                text += " 电视已运行：[" + uptime + "]";
                if (firstClock) text += " 开机时间 [" + firstClock + "]";
            }
            tvEl.textContent = text;
            tvEl.className = "SimpleNote wst-ok";
        } else {
            tvEl.textContent = "离线（ping 不通）" + (lastClock ? " 最后在线 [" + lastClock + "]" : "");
            tvEl.className = "SimpleNote wst-err";
        }
    }

    var actEl = byId("wst-activity");
    if (actEl) {
        if (s.saved_activity) {
            actEl.textContent = s.saved_activity;
            actEl.className = "SimpleNote wst-ok";
        } else {
            actEl.textContent = "未缓存（首次拉起成功后自动保存）";
            actEl.className = "SimpleNote wst-muted";
        }
    }

    renderAppState(s);
    loadLog(forceScroll);
}

function refresh(fillInputs, forceScroll) {
    if (wstInFlight || wstBusy) return;
    wstInFlight = true;
    if (fillInputs) {
        byId("wst-state").textContent = "读取中…";
        byId("wst-state").className = "SimpleNote";
    }
    apiCall("wakeuptvapp_status.sh", [1], {}, function(data, err) {
        wstInFlight = false;
        renderState(data, err, !!fillInputs, !!forceScroll);
    });
}

function syncAutoRefresh() {
    if (wstTimer) {
        clearInterval(wstTimer);
        wstTimer = null;
    }
    var cb = byId("wst-auto");
    if (cb && cb.checked) {
        wstTimer = setInterval(function() {
            refresh(false, false);
        }, 10000);
    }
}

function collectParamFields() {
    return {
        wakeuptvapp_target: byId("wst-target").value.trim(),
        wakeuptvapp_package: byId("wst-pkg").value.trim(),
        wakeuptvapp_ping_interval: byId("wst-ping-interval").value.trim(),
        wakeuptvapp_interval: byId("wst-interval").value.trim()
    };
}

function init() {
    var skin = '<% nvram_get("sc_skin"); %>'.trim().toUpperCase();
    if (skin === "TX") skin = "TS";
    if (["ASUSWRT", "ROG", "TS", "TUF"].indexOf(skin) !== -1) {
        document.getElementById("app").setAttribute("skin", skin);
    }
    if (typeof show_menu === "function") {
        show_menu(menu_hook);
    }

    byId("wst-autostart").onchange = function() {
        var asw = byId("wst-autostart");
        var on = !!asw.checked;
        setBusy(true);
        setAutoLabel(on, "正在保存…");
        apiCall("wakeuptvapp_config.sh", ["set_autostart"], { wakeuptvapp_autostart: on ? "1" : "0" }, function(resp, err) {
            setBusy(false);
            if (!resp || resp.result !== "autostart_saved") {
                asw.checked = !on;
                setAutoLabel(asw.checked);
                setActionMsg("开机启动设置失败：" + (err || JSON.stringify(resp)), "wst-err");
                return;
            }
            setAutoLabel(on);
            setActionMsg(on ? "开机启动已开启" : "开机启动已关闭", "wst-ok");
        });
    };

    byId("wst-log-enabled").onchange = function() {
        var le = byId("wst-log-enabled");
        var on = !!le.checked;
        setBusy(true);
        apiCall("wakeuptvapp_config.sh", ["set_log_enabled"], { wakeuptvapp_log_enabled: on ? "1" : "0" }, function(resp, err) {
            setBusy(false);
            if (!resp || resp.result !== "log_enabled_saved") {
                le.checked = !on;
                setActionMsg("日志开关设置失败：" + (err || JSON.stringify(resp)), "wst-err");
                return;
            }
            setActionMsg(on ? "日志开关已开启" : "日志开关已关闭", "wst-ok");
            refresh(false, true);
        });
    };

    byId("wst-verbose").onchange = function() {
        var vb = byId("wst-verbose");
        var on = !!vb.checked;
        setBusy(true);
        apiCall("wakeuptvapp_config.sh", ["set_verbose"], { wakeuptvapp_verbose: on ? "1" : "0" }, function(resp, err) {
            setBusy(false);
            if (!resp || resp.result !== "verbose_saved") {
                vb.checked = !on;
                setActionMsg("详细日志设置失败：" + (err || JSON.stringify(resp)), "wst-err");
                return;
            }
            setActionMsg(on ? "详细日志已开启" : "详细日志已关闭", "wst-ok");
        });
    };

    byId("wst-enable").onchange = function() {
        var sw = byId("wst-enable");
        var wantOn = !!sw.checked;
        setBusy(true);
        setActionMsg("", "");
        if (wantOn) {
            setSwitchLabel(true, "正在开启…");
            var fields = collectParamFields();
            fields.wakeuptvapp_enable = "1";
            apiCall("wakeuptvapp_config.sh", ["web_apply"], fields, function(resp, err) {
                setBusy(false);
                if (resp && resp.result === "adb_failed") {
                    sw.checked = false;
                    setSwitchLabel(false, "");
                    setActionMsg("adb 检测失败，已自动关闭监控（请查看日志）", "wst-err");
                    refresh(false, true);
                    return;
                }
                if (!resp || resp.result !== "saved") {
                    sw.checked = false;
                    setSwitchLabel(false, "");
                    setActionMsg("开启失败：" + (err || JSON.stringify(resp)), "wst-err");
                    loadLog(true);
                    return;
                }
                setSwitchLabel(true, "");
                setActionMsg("监控服务已开启", "wst-ok");
                setTimeout(function() { refresh(true, true); }, 1000);
            });
        } else {
            setSwitchLabel(false, "正在关闭…");
            apiCall("wakeuptvapp_config.sh", ["stop"], {}, function(resp, err) {
                setBusy(false);
                if (!resp || resp.result !== "stopped") {
                    sw.checked = true;
                    setSwitchLabel(true, "");
                    setActionMsg("关闭失败：" + (err || JSON.stringify(resp)), "wst-err");
                    loadLog(true);
                    return;
                }
                setSwitchLabel(false, "");
                setActionMsg("监控服务已关闭", "wst-muted");
                refresh(false, true);
            });
        }
    };

    byId("wst-save").onclick = function() {
        setBusy(true);
        setActionMsg("正在保存参数…", "wst-muted");
        apiCall("wakeuptvapp_config.sh", ["save_params"], collectParamFields(), function(resp, err) {
            setBusy(false);
            if (!resp || resp.result !== "params_saved") {
                setActionMsg("保存失败：" + (err || JSON.stringify(resp)), "wst-err");
                loadLog(true);
                return;
            }
            setActionMsg("参数已保存", "wst-ok");
            setTimeout(function() { refresh(true, true); }, 600);
        });
    };

    byId("wst-check").onclick = function() {
        setBusy(true);
        setActionMsg("", "");
        byId("wst-app").textContent = "正在检测设备与 App…";
        byId("wst-app").className = "SimpleNote";
        apiCall("wakeuptvapp_status.sh", [2], {}, function(resp, err) {
            setBusy(false);
            renderState(resp, err, false, true);
        });
    };

    byId("wst-restart").onclick = function() {
        setBusy(true);
        setActionMsg("正在停止并重启应用…", "wst-muted");
        byId("wst-app").textContent = "正在停止并重启目标 App…";
        byId("wst-app").className = "SimpleNote";
        apiCall("wakeuptvapp_status.sh", [4], {}, function(resp, err) {
            setBusy(false);
            renderState(resp, err, false, true);
            var s = unwrapPayload(resp);
            if (s && (s.app_code === "woken" || s.app_code === "running")) {
                setActionMsg("应用已重启" + (s.app_pid ? "（PID " + s.app_pid + "）" : ""), "wst-ok");
            } else if (s && s.app_code === "tv_offline") {
                setActionMsg("TV 离线，无法重启应用", "wst-err");
            } else {
                setActionMsg("重启应用失败，请查看下方日志", "wst-err");
            }
        });
    };

    byId("wst-refresh").onclick = function() {
        setActionMsg("", "");
        refresh(true, true);
    };

    byId("wst-clear").onclick = function() {
        setActionMsg("", "");
        apiCall("wakeuptvapp_status.sh", [3], {}, function(resp, err) {
            renderState(resp, err, false, true);
        });
    };

    byId("wst-auto").onchange = syncAutoRefresh;

    refresh(true, true);
    syncAutoRefresh();
}
</script>
</head>
<body id="app" skin="ASUSWRT" onload="init();">
<div id="TopBanner"></div>
<div id="Loading" class="popup_bg"></div>
<table class="content" align="center" cellpadding="0" cellspacing="0">
    <tr>
        <td width="17">&nbsp;</td>
        <td valign="top" width="202">
            <div id="mainMenu"></div>
            <div id="subMenu"></div>
        </td>
        <td valign="top">
            <div id="tabMenu" class="submenuBlock"></div>
            <table width="98%" border="0" align="left" cellpadding="0" cellspacing="0">
                <tr>
                    <td align="left" valign="top">
                        <table width="760px" border="0" cellpadding="8" cellspacing="0" bordercolor="#6b8fa3" class="FormTitle" id="FormTitle">
                            <tr>
                                <td bgcolor="#4D595D" valign="top" id="wakeuptvapp-panel">
                                    <div class="wst-heading">
                                        <div class="formfonttitle">唤醒电视APP<span id="wst-ver" class="wst-ver"></span></div>
                                        <a class="wst-back" href="/Module_Softcenter.asp" title="返回软件中心">
                                            <img src="/images/backprev.png" alt="返回软件中心" onmouseover="this.src='/images/backprevclick.png'" onmouseout="this.src='/images/backprev.png'">
                                        </a>
                                    </div>
                                    <div class="splitLine wst-rule"></div>
                                    <ol class="wst-note-box">
                                        <li>定期 ping 检测 Android TV 是否上线；上线后立即检查目标 App 进程是否存在，随后每间隔指定分钟复查，未运行则通过 adb 自动拉起（前台或后台运行均视为正常）。</li>
                                        <li>本插件已内置 aarch64 静态版 adb（位于 <code>/koolshare/bin/adb</code>）；若其他机型架构不同，可自行替换并赋予 <code>chmod 755</code>。</li>
                                    </ol>
                                    <div class="splitLine wst-rule"></div>
                                    <table width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable">
                                        <thead>
                                            <tr>
                                                <td colspan="2">运行状态与参数设置</td>
                                            </tr>
                                        </thead>
                                        <tr>
                                            <th>开机启动</th>
                                            <td>
                                                <div class="wst-switch-wrap">
                                                    <label class="wst-switch" title="路由器重启后是否自动开启监控服务">
                                                        <input id="wst-autostart" type="checkbox" checked="checked">
                                                        <span class="wst-slider"></span>
                                                    </label>
                                                    <span id="wst-autostart-text" class="SimpleNote wst-muted">读取中…</span>
                                                </div>
                                            </td>
                                        </tr>
                                        <tr>
                                            <th>监控服务开启</th>
                                            <td>
                                                <div class="wst-switch-wrap">
                                                    <label class="wst-switch" title="开启或关闭后台监控服务">
                                                        <input id="wst-enable" type="checkbox">
                                                        <span class="wst-slider"></span>
                                                    </label>
                                                    <span id="wst-enable-text" class="SimpleNote wst-muted">读取中…</span>
                                                </div>
                                            </td>
                                        </tr>
                                        <tr>
                                            <th>服务状态</th>
                                            <td><span id="wst-state" class="SimpleNote">读取中…</span></td>
                                        </tr>
                                        <tr>
                                            <th>TV 状态</th>
                                            <td><span id="wst-tv" class="SimpleNote">读取中…</span></td>
                                        </tr>
                                        <tr>
                                            <th>目标 App 状态</th>
                                            <td><span id="wst-app" class="SimpleNote">读取中…</span></td>
                                        </tr>
                                        <tr>
                                            <th><label for="wst-target">Android TV 地址</label></th>
                                            <td>
                                                <input id="wst-target" class="input_ss_table wst-input" type="text" value="192.168.50.10:5555" autocomplete="off">
                                                <span class="wst-hint">格式 IP:端口，默认端口 5555</span>
                                            </td>
                                        </tr>
                                        <tr>
                                            <th><label for="wst-pkg">目标包名</label></th>
                                            <td>
                                                <input id="wst-pkg" class="input_ss_table wst-input" type="text" value="com.example.tv" autocomplete="off">
                                                <span class="wst-hint">填包名（自动探测并缓存入口）或填 包名/Activity</span>
                                            </td>
                                        </tr>
                                        <tr>
                                            <th>已缓存启动入口</th>
                                            <td><span id="wst-activity" class="SimpleNote wst-muted">未缓存（首次拉起成功后自动保存）</span></td>
                                        </tr>
                                        <tr>
                                            <th><label for="wst-ping-interval">上线检测间隔（秒）</label></th>
                                            <td>
                                                <input id="wst-ping-interval" class="input_ss_table wst-input" type="text" value="30" autocomplete="off">
                                                <span class="wst-hint">5–3600 秒</span>
                                            </td>
                                        </tr>
                                        <tr>
                                            <th><label for="wst-interval">App 检查间隔（分钟）</label></th>
                                            <td>
                                                <input id="wst-interval" class="input_ss_table wst-input" type="text" value="3" autocomplete="off">
                                                <span class="wst-hint">1–1440 分钟</span>
                                            </td>
                                        </tr>
                                    </table>
                                    <div class="wst-actions">
                                        <button id="wst-save" class="ks_btn" type="button">保存参数</button>
                                        <button id="wst-check" class="ks_btn" type="button">立即检测</button>
                                        <button id="wst-restart" class="ks_btn" type="button">重启应用</button>
                                        <button id="wst-refresh" class="ks_btn" type="button">刷新状态</button>
                                        <button id="wst-clear" class="ks_btn" type="button">清空日志</button>
                                        <span id="wst-msg" class="wst-msg"></span>
                                    </div>
                                    <div class="wst-log-header">
                                        <span class="wst-log-title">运行日志</span>
                                        <span class="wst-log-opts">
                                            <label class="wst-autorefresh" title="关闭后所有事件都不再写入日志，默认开启"><input id="wst-log-enabled" type="checkbox" checked="checked"> 日志开关</label>
                                            <label class="wst-autorefresh" title="开启后记录 adb 连接、pidof 等细节日志，默认关闭以保持日志简洁"><input id="wst-verbose" type="checkbox"> 详细日志</label>
                                            <label class="wst-autorefresh" title="仅定时拉取路由器最新状态与日志显示到网页，不影响后台监控间隔"><input id="wst-auto" type="checkbox" checked="checked"> 页面自动刷新 (10s)</label>
                                        </span>
                                    </div>
                                    <div class="soft_setting_log">
                                        <textarea id="wst-log" class="soft_setting_log1" readonly="readonly" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false" placeholder="暂无日志记录。"></textarea>
                                    </div>
                                </td>
                            </tr>
                        </table>
                    </td>
                </tr>
            </table>
        </td>
    </tr>
</table>
<div id="footer"></div>
</body>
</html>
