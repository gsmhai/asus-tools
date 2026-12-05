{
    "module": "wakeuptvapp",
    "version": "1.0.3",
    "title": "唤醒电视APP",
    "description": "检测 Android TV 上线后自动用 adb 拉起 com.example.tv",
    "author": "rogsoft",
    "tags": "工具",
    "home_url": "Module_wakeuptvapp.asp",
    "link": "",
    "changelog": "1.0.3: 新增「重启应用」按钮：执行 am force-stop 强行停止目标包名，等待进程退出及媒体/界面资源释放（2秒，进程残留最多等4秒）后按优先级重新拉起并校验新 PID",
    "platforms": [
        "hnd",
        "mtk",
        "qca",
        "ipq32",
        "ipq64"
    ],
    "build_date": "2026-12-05_23:01:25",
    "md5": "1d2c4df8aacb50e2891981f5da5539a6"
}
