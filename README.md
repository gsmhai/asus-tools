# asus-tools

基于官方 [koolshare/rogsoft](https://github.com/koolshare/rogsoft)（KoolShare / KoolCenter 1.5 代软件中心）精简整理的个人华硕路由器多插件开发与离线打包仓库。

适用固件：华硕 KoolShare 官改 / 梅林改版固件（`hnd` / `axhnd` / `axhnd.675x`、`mtk`、`qca`、`ipq32`、`ipq64` 等 1.5 代软件中心平台）。

---

## 目录结构

```text
asus-tools/
├── build.py                         # 统一离线打包与脚手架工具（已修复 Windows CRLF 问题）
├── .gitignore
├── .gitattributes                   # 强制 .sh / .asp / .valid / version 使用 LF 换行
├── README.md
├── 华硕路由器软件中心开发指南.md     # 官方插件开发与多平台打包规范参考
└── wakeuptvapp/                 # 示例插件目录（每个插件一个独立目录）
    ├── config.json.js               # 插件元数据、版本号与支持平台
    ├── version                      # 打包生成的版本号与 MD5（两行）
    ├── wakeuptvapp.tar.gz       # 本地打包生成的离线安装包（默认 git 忽略）
    └── wakeuptvapp/             # 压缩包唯一顶层目录，与 module 名一致
        ├── .valid                   # 默认目标平台标记（如 hnd）
        ├── install.sh               # 安装脚本
        ├── uninstall.sh             # 卸载脚本
        ├── bin-hnd/                 # 按平台存放的二进制（如 adb）
        ├── res/icon-wakeuptvapp.png
        ├── scripts/                 # 后端 Shell 脚本
        └── webs/Module_wakeuptvapp.asp
```

---

## 快速使用

环境要求：仅需 **Python 3**（脚本仅使用标准库，无需额外依赖）。

### 1. 打包已有插件

`build.py` 以**当前工作目录**作为插件根目录读取 `config.json.js`，因此需先进入插件子目录再调用根目录的 `build.py`：

```powershell
# Windows PowerShell 示例（打包 hnd 平台）
cd wakeuptvapp
python ..\build.py --platform hnd
```

```sh
# Linux / macOS 示例
cd wakeuptvapp
python3 ../build.py --platform hnd
```

打包完成后会在插件目录生成：
- `<module>.tar.gz`：离线安装包（确定性构建，同源码同版本 MD5 完全一致）
- `version`：记录版本号与离线包 MD5
- `config.json.js`：自动更新 `md5` 与 `build_date`

> 若省略 `--platform`，默认按 `<module>/.valid` 中指定的平台打包。

### 2. 初始化一个新插件

```powershell
mkdir MyPlugin
cd MyPlugin
python ..\build.py --init
```

按提示输入插件英文名（小写字母开头，仅含 `a-z`、`0-9`、`_`）、标题、简介、目标平台和二进制布局，即可自动生成标准目录与示例文件。

### 3. 在路由器上离线安装

1. 打开路由器后台 **软件中心 → 离线安装**。
2. 选择对应平台的 `<module>.tar.gz` 上传安装，查看安装日志。
3. 安装完成后返回软件中心即可看到插件图标并进入配置页。

---

## 本仓库 `build.py` 说明

根目录的 `build.py` 源自 [koolshare/rogsoft](https://github.com/koolshare/rogsoft) 根目录的构建工具，并针对 **Windows 开发环境** 做了两项关键加固：

1. **强制纯 LF 换行**：生成 `.valid`、`version`、`config.json.js` 及模板脚本时显式使用 `newline="\n"`，避免 Windows 默认写出 `\r\n` 导致 `dbus` 写入带 `\r` 的版本号、进而破坏软件中心 `/_api/soft` 的 JSON 响应。
2. **构建期 CRLF 拦检**：打包阶段自动检查 `.sh`、`.asp`、`.valid`、`version`，如检测到 `\r` 字节直接中止构建。

---

## 路由器插件开发避坑备忘

面向华硕 KoolShare 386 / 388 等 BusyBox 环境开发新插件时，建议遵守以下约定：

- **统一使用 Unix LF 换行**：所有 `.sh` / `.asp` / `.valid` / `version` 严禁包含 `\r\n`（已通过 `.gitattributes` 和 `build.py` 双重兜底）。
- **不要定义名为 `echo_date()` 的函数**：`/koolshare/scripts/base.sh` 已定义 `alias echo_date=...`，在 BusyBox `ash` 中先引入 `base.sh` 再定义同名函数会直接报语法错；请改用带插件前缀的函数名（如 `myplugin_log()`）。
- **BusyBox 命令兼容性**：固件默认通常没有 `nohup`、`command -v`、`which`；后台拉起守护进程请用软件中心自带的 `/koolshare/bin/start-stop-daemon -S -b -m -p ...`。
- **开机启动不要阻塞**：`/koolshare/init.d/S95<module>.sh` 应软链到支持 `start|stop|restart` 且立刻返回的 `<module>_config.sh`，切勿直接软链到前台死循环脚本，否则会卡死 `ks-wan-start.sh`。
- **`httpdb` 接口与日志分离**：`httpdb` 拼接 `{"result": "%s"}` 时不做 JSON 转义；状态接口建议只返回不含引号/换行的短字段（或 Base64），日志直接写入 `/tmp/upload/<module>_log.txt` 并由前端通过 `GET /_temp/<module>_log.txt` 读取。
- **持久化运行数据放 JFFS**：路由器根分区 `/` 是只读 SquashFS，需要持久化的运行文件（如密钥、配置）请放到 `/koolshare/configs/<module>/`，不要依赖 `/tmp` 或默认 `$HOME`。

---

## 当前包含插件

| 目录 | 模块名 | 说明 | 支持平台 |
| --- | --- | --- | --- |
| `wakeuptvapp` | `wakeuptvapp` | 定时 ping 检测 Android TV 上线，上线后通过内置 `adb` 自动检查并拉起指定 App（默认 `com.example.tv`） | `hnd`（含 `bin-ipq64`/`bin-mtk` 二进制） |

---

## 参考资料

- 上游官方仓库：[https://github.com/koolshare/rogsoft](https://github.com/koolshare/rogsoft)
- 本地开发规范：[华硕路由器软件中心开发指南.md](华硕路由器软件中心开发指南.md)
  - 注：若将来某个插件需要向官方软件中心申请上架（接入 `modules.json`），需将该插件目录单独拆分为独立 Git 仓库，使仓库根目录直接包含 `config.json.js` 与 `<module>/`。
