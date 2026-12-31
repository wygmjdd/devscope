# DevScope

在一个 macOS 窗口查看本机服务端口和 AI Skills。应用使用 Swift 6 与 AppKit，面向 Apple Silicon。关闭窗口即退出，无常驻后台服务，无需管理员权限。

## 使用

- 按 `⌘1` 查看端口，按 `⌘2` 查看 Skills。按 `⌘F` 搜索，按 `⌘R` 重新读取当前列表。
- 在端口页搜索端口号、项目、进程、容器、地址或 PID。双击行复制地址和端口。通配地址按本机回环地址复制。
- 在 Skills 页搜索名称、说明、来源或安装路径。双击行在访达中定位 `SKILL.md`。悬停可看完整说明和路径。
- 选中一行后按 `⌘Return` 也能执行双击操作。

### 端口统计

统计 TCP 监听端口和已绑定且没有固定对端的 UDP 端口。排除普通出站连接，按协议与端口号去重。同一端口由多个进程共享时，每个 PID 占一行，端口总数只计一次。同一进程的 IPv4 和 IPv6 绑定合并显示。

应用使用 macOS 的 `nettop` 获取单次快照。若无法读取，改用 `lsof` 并在底部标出“当前用户可见”。默认每 10 秒刷新一次，仅在端口页位于前台时生效。可以用左下角复选框暂停。

“开发项目”按常见运行时的工作目录识别项目，Python 的 `http.server` 还会读取指定的服务目录。项目名是根据路径推断的，可对照进程名和 PID 确认。Docker Desktop 运行时，应用通过本地 Unix 套接字读取端口映射。无法读取映射时保留原进程名。

### Skill 范围和更新

扫描当前用户的 Agents、Codex、Claude Code、Cursor、Pencil、CodeBuddy、Kiro、Mavis、MiniMax 和 Alma 全局目录，以及 Codex、Cursor、Orca 的内置技能，Codex、Cursor、Claude Code 的插件缓存和 VS Code 扩展。统计按实际安装目录合并软链接。同名的独立副本会分别列出。插件缓存可能含未启用的条目。项目内单独安装的 Skill 不在扫描范围内。

“刷新”仅重读本机文件。“检查更新”会联网检查所有支持更新的条目。“更新”一次只处理所选条目，先提示来源并要求确认。只有 `~/.agents/.skill-lock.json` 中可核实 GitHub 来源、路径匹配的全局安装可直接更新。自建目录和软链接由原安装方式维护，内置与插件 Skill 跟随所属应用或插件更新。

更新依赖本机的 `/opt/homebrew/bin/npx` 和 `skills@1.12.2`，仅在检查或更新时启动。npm 缓存缺失时会下载该版本。受限仓库需要本机具备读取权限。更新可能覆盖本地编辑，共享目录的应用会一起生效。

每次更新前都会将原目录和安装记录复制到 `~/Library/Application Support/DevScope/Backups/` 下的独立目录。备份失败会中止更新。手动恢复时只恢复对应 Skill 的文件和安装记录条目，避免覆盖其他 Skill 后续的更新。

## 本机构建

需要 Apple Silicon Mac、macOS 14 或更高版本和支持 Swift 6 的 Xcode Command Line Tools。应用本身没有第三方库依赖。在仓库根目录执行以下命令。

```sh
make test
make install
open "$HOME/Applications/DevScope.app"
```

`make run` 可直接运行构建目录里的 App。构建使用本机临时签名，适用于个人使用。重新安装前先退出正在运行的版本。

离线测试会在临时目录构造 Skill 和安装记录，验证端口去重、协议过滤、Docker 映射、软链接合并、更新来源校验与备份。测试不会修改真实安装。
