# DevScope

在一个 macOS 窗口查看本机端口、管理 AI Skills 和打开惠普随身 Wi-Fi 控制面板。应用使用 Swift 6、AppKit 和 WebKit，面向 Apple Silicon。关闭窗口即退出，无常驻后台服务，无需管理员权限。

## 使用

- 按 `⌘1` 查看端口，按 `⌘2` 查看 Skills，按 `⌘3` 进入随身 Wi-Fi 页。列表支持 `⌘F` 搜索和 `⌘R` 刷新。
- 在端口页搜索端口号、项目、进程、容器、地址或 PID。双击行复制地址和端口。通配地址按本机回环地址复制。
- 在 Skills 页搜索名称、说明、来源或安装路径。双击行在访达中定位 `SKILL.md`。悬停可看完整说明和路径。
- 选中一行后按 `⌘Return` 也能执行双击操作。

### 惠普随身 Wi-Fi

1. 确认 Mac 已连接到自己的随身 Wi-Fi。其他网络也可能使用 `192.168.0.1`，仅凭这个地址无法识别设备。
2. 按 `⌘3`，点“打开控制面板”。地址已固定，启动应用和切换到此页都不会主动连接。默认使用 HTTP，传输未加密。若设备支持受信任的 HTTPS，请优先选 HTTPS。构建只为 `192.168.0.1` 声明了 [HTTP 例外](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsexceptiondomains)，保留系统的证书校验。
3. 首次在设备原网页中登录。如果页面有“保持登录”选项，可自行勾选。按 `⌘R` 回到设备首页。关闭面板或切换栏目会卸载网页。

DevScope 使用独立的 [WebKit 网站数据区](https://developer.apple.com/documentation/webkit/wkwebsitedatastore/init%28foridentifier%3A%29) 复用持久 Cookie 和网站数据。设备可能只发临时 Cookie，也可能在重启或超时后让登录失效。此时需要重新登录。点“清除登录状态…”并确认，只会移除本机面板的网站数据，不会改动设备或删除钥匙串条目。

**可选的钥匙串配置**　如需保存凭据，可在 Mac 的“密码”App 中选择“全部”并点“新建密码”，为面板地址添加自己的登录项，具体步骤见 [Apple 使用指南](https://support.apple.com/zh-cn/guide/passwords/mchla6acb8cb/3.0/mac/27)。如果登录页提供系统自动填充建议，请确认当前设备后自行选择。DevScope 不读取或写入钥匙串，不抓取表单内容，也不代为提交登录。

### 端口统计

统计 TCP 监听端口和已绑定且没有固定对端的 UDP 端口。排除普通出站连接，按协议与端口号去重。同一端口由多个进程共享时，每个 PID 占一行，端口总数只计一次。同一进程的 IPv4 和 IPv6 绑定合并显示。

应用使用 macOS 的 `nettop` 获取单次快照。若无法读取，改用 `lsof` 并在底部标出“当前用户可见”。默认每 10 秒刷新一次，仅在端口页位于前台时生效。可以用左下角复选框暂停。

“开发项目”按常见运行时的工作目录识别项目，Python 的 `http.server` 还会读取指定的服务目录。项目名是根据路径推断的，可对照进程名和 PID 确认。Docker Desktop 运行时，应用通过本地 Unix 套接字读取端口映射。无法读取映射时保留原进程名。

### 停止服务

点击端口行右侧的“停止”，确认框会列出同一进程或容器在本机监听的端口，包括被筛选隐藏的行。确认后再次核对目标与端口，发生变化时取消操作。普通进程只发送 `SIGTERM`。Docker 仅按完整容器 ID 停止对应容器，等待 10 秒后 Docker 可能强制结束容器进程。系统进程、其他用户的进程和无法核实的目标禁用此按钮。

Imorph 使用 `~/work/msxf/imorph/start-local.sh` 的单项停止命令。只支持整组停止的服务会禁用按钮。停止 RAGFlow 也会停止 worker，前台联动运行的环境可能随单项服务一起退出。

### Skill 范围和更新

扫描当前用户的 Agents、Codex、Claude Code、Cursor、Pencil、CodeBuddy、Kiro、Mavis、MiniMax 和 Alma 全局目录，以及 Codex、Cursor、Orca 的内置技能，Codex、Cursor、Claude Code 的插件缓存和 VS Code 扩展。统计按实际安装目录合并软链接。同名的独立副本会分别列出。插件缓存可能含未启用的条目。项目内单独安装的 Skill 不在扫描范围内。

“刷新”仅重读本机文件。“检查更新”会联网检查所有支持更新的条目。只有 `~/.agents/.skill-lock.json` 中可核实 GitHub 来源、路径匹配的全局安装可直接更新。自建目录和软链接由原安装方式维护，内置与插件 Skill 跟随所属应用或插件更新。

点击行内“更新”处理单项。在“全部 Skills”或“支持更新”页点击“批量更新”，可以在当前搜索结果中勾选条目。默认选中所有可更新项，跳过本轮已确认为最新的条目。确认后统一备份，再执行更新。底部会显示已更新、已是最新和未完成的数量，部分失败时会列出原因。

检查或更新期间，列表底部会显示已用时间和当前步骤。备份、检查来源和安装按阶段计数，等待网络时显示动态进度条。右下角的“详情”可展开带时间的执行记录，查看命令、备份位置、CLI 输出、各项结果和失败原因。进度来自 CLI 的实时输出，最终状态以命令返回的 JSON 为准。

收起详情或切换到端口页不会中断任务。完成后可重新展开并选中复制文字。DevScope 仅在内存中保留最近一次执行记录，刷新 Skills、开始下一次任务或退出时清空。

更新依赖本机的 `/opt/homebrew/bin/npx` 和 `skills@1.12.2`，仅在检查或更新时启动。npm 缓存缺失时会下载该版本。受限仓库需要本机具备读取权限。更新可能覆盖本地编辑，共享目录的应用会一起生效。

每次更新前都会将原目录和安装记录复制到 `~/Library/Application Support/DevScope/Backups/` 下的独立目录。备份失败会中止更新。手动恢复时只恢复对应 Skill 的文件和安装记录条目，避免覆盖其他 Skill 后续的更新。

## 本机构建

需要 Apple Silicon Mac、macOS 14 或更高版本和支持 Swift 6 的 Xcode Command Line Tools。应用本身没有第三方库依赖。在仓库根目录执行以下命令。

```sh
make test
make install
open "$HOME/Applications/DevScope.app"
```

`make all` 只在 `.build/` 中生成应用，`make run` 可直接运行构建目录里的 App。构建使用本机临时签名，适用于个人使用。重新安装前先退出正在运行的版本。

离线测试会在临时目录构造 Skill 和安装记录，验证端口去重、协议过滤、Docker 映射、停止范围、软链接合并、更新来源校验与批量备份。测试不会停止已有服务或修改真实安装。

`make test-wifi` 还会用系统 Python 3 启动仅绑定 `127.0.0.1` 的临时模拟页面，用独立的测试数据区验证 WebKit 加载、跨进程保留 Cookie 和清除会话。测试不访问实际设备，无需账号或密码。
