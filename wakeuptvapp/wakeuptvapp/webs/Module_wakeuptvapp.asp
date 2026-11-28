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
#wakeuptvapp-panel .wst-log-title { margin: 10px 2px 6px; font-size: 13px; font-weight: bold; }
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
#wst-tv.wst-online { color: #2ea44f; font-weight: bold; }
#wst-tv.wst-offline { color: #e74c3c; font-weight: bold; }
</style>
<script>
var wstReqId = Math.floor(Math.random() * 50000000) + 1;

function nextId() {
    wstReqId = (wstReqId + 1) % 99999999;
    if (wstReqId < 1) wstReqId = 1;
    return wstReqId;
}

function byId(id) { return document.getElementById(id); }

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
        adb_path: p[10] || ""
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

function loadLog(adbState) {
    $.ajax({
        type: "GET",
        url: "/_temp/wakeuptvapp_log.txt",
        dataType: "text",
        cache: false,
        timeout: 10000,
        success: function(text) {
            var content = text || "";
            if (adbState === "missing") {
                content += (content ? "\n" : "") + "提示：当前未检测到 adb，请将兼容的 ARM 静态版 adb 放到 /koolshare/bin/adb 并执行 chmod 755 /koolshare/bin/adb。";
            } else if (adbState === "bad") {
                content += (content ? "\n" : "") + "提示：检测到 adb 文件但无法在当前路由器架构下执行，请更换兼容的静态编译 ARM 版 adb。";
            }
            var box = byId("wst-log");
            box.value = content;
            box.scrollTop = box.scrollHeight;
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
    var ids = ["wst-save", "wst-stop", "wst-check", "wst-refresh", "wst-clear"];
    for (var i = 0; i < ids.length; i++) {
        var el = byId(ids[i]);
        if (el) el.disabled = !!busy;
    }
}

function formatAdbText(adbState, adbPath) {
    if (adbState === "ok") return "可用" + (adbPath ? " (" + adbPath + ")" : "");
    if (adbState === "bad") return "不可运行（架构/依赖不兼容）";
    return "未找到";
}

function renderState(resp, errDetail) {
    var s = unwrapPayload(resp);
    if (!s || typeof s !== "object" || s.enable === undefined) {
        var raw = errDetail || (resp ? JSON.stringify(resp) : "(无响应)");
        byId("wst-state").textContent = "状态读取失败：" + String(raw).substring(0, 160);
        var tvEl0 = byId("wst-tv");
        if (tvEl0) { tvEl0.textContent = "未知"; tvEl0.className = "SimpleNote"; }
        loadLog("");
        return;
    }
    if (s.version) {
        byId("wst-ver").textContent = "v" + s.version;
    }
    byId("wst-target").value = s.target || "";
    byId("wst-pkg").value = s.pkg || "";
    byId("wst-ping-interval").value = s.ping_interval || "30";
    byId("wst-interval").value = s.interval || "3";
    byId("wst-state").textContent =
        "守护：" + (s.daemon === "running" ? "运行中" : "已停止") +
        " · 开关：" + (s.enable === "1" ? "开" : "关") +
        " · adb：" + formatAdbText(s.adb, s.adb_path);

    var tvEl = byId("wst-tv");
    if (tvEl) {
        var online = s.device === "online";
        tvEl.textContent = online
            ? ("在线（ping 通" + (s.ping_ms ? "，" + s.ping_ms : "") + "）")
            : "离线（ping 不通）";
        tvEl.className = "SimpleNote " + (online ? "wst-online" : "wst-offline");
    }

    loadLog(s.adb);
}

function refresh() {
    byId("wst-state").textContent = "读取中…";
    apiCall("wakeuptvapp_status.sh", [1], {}, function(data, err) {
        renderState(data, err);
    });
}

function collectFields() {
    return {
        wakeuptvapp_target: byId("wst-target").value.trim(),
        wakeuptvapp_package: byId("wst-pkg").value.trim(),
        wakeuptvapp_ping_interval: byId("wst-ping-interval").value.trim(),
        wakeuptvapp_interval: byId("wst-interval").value.trim(),
        wakeuptvapp_enable: "1"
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

    byId("wst-save").onclick = function() {
        setBusy(true);
        byId("wst-state").textContent = "正在保存并启动…";
        apiCall("wakeuptvapp_config.sh", ["web_apply"], collectFields(), function(resp, err) {
            setBusy(false);
            if (!resp || resp.result !== "saved") {
                byId("wst-state").textContent = "保存失败：" + (err || JSON.stringify(resp));
                loadLog("");
                return;
            }
            setTimeout(refresh, 800);
        });
    };

    byId("wst-stop").onclick = function() {
        setBusy(true);
        byId("wst-state").textContent = "正在停止…";
        apiCall("wakeuptvapp_config.sh", ["stop"], {}, function(resp, err) {
            setBusy(false);
            if (!resp || resp.result !== "stopped") {
                byId("wst-state").textContent = "停止失败：" + (err || JSON.stringify(resp));
                loadLog("");
                return;
            }
            refresh();
        });
    };

    byId("wst-check").onclick = function() {
        setBusy(true);
        byId("wst-state").textContent = "正在检测设备与 App…";
        apiCall("wakeuptvapp_status.sh", [2], {}, function(resp, err) {
            setBusy(false);
            renderState(resp, err);
        });
    };

    byId("wst-refresh").onclick = refresh;

    byId("wst-clear").onclick = function() {
        apiCall("wakeuptvapp_status.sh", [3], {}, function(resp, err) {
            renderState(resp, err);
        });
    };

    refresh();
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
                                        <li>定期 ping 检测 Android TV 是否上线，上线后通过 adb 检查指定 App 进程是否存在，未运行则自动拉起（前台或后台运行均视为正常）。</li>
                                        <li>路由器固件默认不含 adb，请将兼容的 ARM 静态版 adb 放入 <code>/koolshare/bin/adb</code> 并赋予可执行权限（<code>chmod 755</code>）。</li>
                                    </ol>
                                    <div class="splitLine wst-rule"></div>
                                    <table width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable">
                                        <thead>
                                            <tr>
                                                <td colspan="2">运行状态与参数设置</td>
                                            </tr>
                                        </thead>
                                        <tr>
                                            <th>TV 状态</th>
                                            <td><span id="wst-tv" class="SimpleNote">读取中…</span></td>
                                        </tr>
                                        <tr>
                                            <th>当前状态</th>
                                            <td><span id="wst-state" class="SimpleNote">读取中…</span></td>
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
                                            </td>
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
                                        <button id="wst-save" class="ks_btn" type="button">保存并启用</button>
                                        <button id="wst-stop" class="ks_btn" type="button">停止服务</button>
                                        <button id="wst-check" class="ks_btn" type="button">立即检测</button>
                                        <button id="wst-refresh" class="ks_btn" type="button">刷新状态</button>
                                        <button id="wst-clear" class="ks_btn" type="button">清空日志</button>
                                    </div>
                                    <div class="wst-log-title">运行日志</div>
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
