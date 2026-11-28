{
    "module": "wakeuptvapp",
    "version": "1.0.2",
    "title": "唤醒电视APP",
    "description": "检测 Android TV 上线后自动用 adb 拉起 com.example.tv",
    "author": "rogsoft",
    "tags": "工具",
    "home_url": "Module_wakeuptvapp.asp",
    "link": "",
    "changelog": "1.0.2: 新增启动入口持久化缓存（wakeuptvapp_activity）：拉起成功后自动保存可用 Activity，保存参数时若包名包含 /Activity 自动同步写入缓存，后续优先直连缓存入口、失效时自动回落探测并更新缓存，网页新增「已缓存启动入口」状态展示",
    "platforms": [
        "hnd",
        "mtk",
        "qca",
        "ipq32",
        "ipq64"
    ],
    "build_date": "2026-11-29_02:23:14",
    "md5": "9ba91bbe95c402e85e84732a09e383cb"
}
