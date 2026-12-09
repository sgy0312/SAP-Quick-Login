# SAP 快捷登录

macOS 上的 SAP GUI for Java 启动器。系统清单从 `SAPGUILandscape.xml` 导入，按系统 + 客户端 + 用户分别保存密码到**本机加密密码库**；启动时生成权限 0600 的临时 `.sapc` 交给 SAP GUI，随后删除。应用不显示在程序坞，只驻留在菜单栏。

## 构建

```bash
./build.sh          # 构建到 build/SAP快捷登录.app
./build.sh --install # 构建并安装到 ~/Applications/SAP 快捷登录.app
```

## 使用

- 双击 `SAP 快捷登录.app`，首次启动会从 `~/Library/Preferences/SAP/SAPGUILandscape.xml` 导入系统清单。
- 保留上一版的 SAP GUI 双栏列表结构；背景使用系统玻璃材质，列表、侧栏和底部栏为半透明层。
- 标题栏可切换“紧凑单列 / SAP GUI 双栏”。
- 主窗口可拖拽边缘自由调整大小，最小 600×480，窗口尺寸会记住。
- 应用图标使用 SAP 图标；菜单栏使用简洁的钥匙图标。
- 点某个系统 → 如未保存密码会提示输入；密码保存到本机加密密码库。
- 主窗口单击系统直接启动 SAP GUI for Java；搜索筛选后按回车登录当前选中项。
- 菜单栏列表单击选中，双击登录；右键选中条目可“修改 / 删除”。
- 条目可以直接拖拽调整顺序；拖到其他工作区的条目或组标题会移动到该组，顺序和分组都保存到 `systems.json`。
- 每个“系统 + 客户端 + 用户”组合在加密密码库中有独立条目；切换 client 时可以分别设置账号和密码。
- “登录语言”在“管理密码”里按系统设置，填两位 SAP 语言代码（EN、ZH、DE 等），会写入连接串的 `lang=`。
- “管理密码”里可以新增系统，修改显示名称、客户端、SAProuter、SAP 用户、登录语言，更新/移除密码，删除系统条目，或重新从 SAP GUI 导入系统清单。

## 说明

- 支持 SAProuter：在“管理密码”或菜单栏“修改”里填写 SAProuter 主机和端口（默认 3299）。
- 密码保存在 `~/Library/Application Support/SAPQuickLogin/vault.json`：PBKDF2-HMAC-SHA256（210,000 次）+ AES-256-GCM，主密码不保存；每次启动需要输入主密码解锁。
- 密码不会写入 `systems.json`，也不会出现在 Swift 代码或 App 包中。
- 第一次创建密码库时，会把旧钥匙串里的密码迁移到加密库并删除对应钥匙串条目。
- 忘记主密码只能删除 `vault.json` 后重新创建；删除会丢失其中保存的所有密码。
- `.sapc` 是按 SAP GUI 8.10 的未公开 `pass=` 参数生成，SAP 大版本升级后建议回归一次。
- 密码含 `&` 时无法用 `.sapc` 方式，App 会提示改用其他方式。
