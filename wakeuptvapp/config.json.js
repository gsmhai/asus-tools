{
    "module": "wakeuptvapp",
    "version": "1.0.1",
    "title": "唤醒电视APP",
    "description": "检测 Android TV 上线后自动用 adb 拉起 com.example.tv",
    "author": "rogsoft",
    "tags": "工具",
    "home_url": "Module_wakeuptvapp.asp",
    "link": "",
    "changelog": "1.0.1: 修复 start-stop-daemon 使用 -x /bin/sh 误判已有 sh 进程导致守护启动失败；取消常规刷新的重复 adb 检测，改为开启服务/首次运行时检测 adb 并在异常时自动关闭开关；优化「目标 App 状态」文案",
    "platforms": [
        "hnd",
        "mtk",
        "qca",
        "ipq32",
        "ipq64"
    ],
    "build_date": "2026-11-29_00:45:05",
    "md5": "3e046b05d11b92c05f9daefbb52beeec"
}
