# Mihomo Linux 安装脚本

一个用于在 Linux 系统上自动化安装和配置 Mihomo 代理软件的部署工具。

## 项目概述

安装脚本通过 GitHub Releases 获取 Mihomo 最新稳定版，并按 Linux 架构选择安装包。

### 核心特性

- **多架构支持**: 自动检测并支持 x86_64、ARM64、ARMv7 架构
- **版本自动选择**: 安装时查询 GitHub 最新稳定版
- **系统集成**: 完整的 systemd 服务配置和管理
- **多前端支持**: 支持 MetaCubeXD 和 Zashboard 两种 Web 管理界面
- **便捷管理**: 提供简化的命令行工具

### 技术实现

- **错误处理**: 完善的异常处理和用户反馈机制
- **系统兼容**: 支持主流 Linux 发行版（Debian、Ubuntu、CentOS、Rocky Linux）

## 系统要求

### 支持的操作系统
- Debian 9+ / Ubuntu 18.04+
- CentOS 7+ / Rocky Linux 8+
- 其他基于 systemd 的 Linux 发行版

### 硬件架构
- x86_64 (AMD64)
- ARM64 (AArch64)
- ARMv7

### 系统权限
- 需要 root 权限执行安装

## 快速开始

### 在线安装

```bash
curl -fsSL https://raw.githubusercontent.com/jwcloverain/mihomo-for-linux-install/master/install.sh | sudo bash
```

### 从克隆的仓库安装

1. 下载项目文件
```bash
git clone https://github.com/jwcloverain/mihomo-for-linux-install.git
cd mihomo-for-linux-install
```

2. 执行安装脚本
```bash
sudo bash install.sh
```

两种方式都需要连接 GitHub。已有安装经确认后更新核心，并保留现有配置和可用的前端。全新安装可选择 MetaCubeXD 或 Zashboard，无交互终端时默认安装 MetaCubeXD。

## 服务管理

安装完成后，系统将提供以下管理命令：

### 基础命令
- `clashon` - 启动 Mihomo 服务
- `clashoff` - 停止 Mihomo 服务
- `clashstatus` - 查看服务状态
- `clashlog` - 查看服务日志
- `clashrestart` - 重启服务
- `clashui` - 查看面板地址
- `clashfrontend` - 前端界面管理
- `clashsub` - 导入或更新订阅
- `clashuninstall` - 完整卸载

### 系统服务
```bash
# 使用 systemctl 管理
systemctl start mihomo
systemctl stop mihomo
systemctl status mihomo
systemctl enable mihomo
systemctl disable mihomo
```

## 配置说明

### 默认配置
- **HTTP 代理端口**: 7890
- **SOCKS5 代理端口**: 7891
- **管理界面端口**: 9090
- **DNS 服务端口**: 53

### 配置文件位置
- 主配置文件: `/etc/mihomo/config.yaml`
- 核心程序: `/etc/mihomo/mihomo`
- 服务文件: `/etc/systemd/system/mihomo.service`

### 导入和更新订阅

```bash
sudo clashsub set       # 输入订阅链接
sudo clashsub update    # 用已保存的链接重新下载
```

订阅链接需返回包含 `proxies` 或 `proxy-providers` 的完整 Clash/Mihomo YAML。脚本用 Mihomo 校验下载的配置，备份原配置到 `/etc/mihomo/config.yaml.bak`，然后替换整个 `config.yaml`。服务正在运行时会重启以应用新配置。如果重启命令失败，脚本会恢复原配置。

输入链接时会隐藏内容，导入成功后将链接保存到仅 root 可读的 `/etc/mihomo/subscription.url`。已安装旧版本的用户也可以在仓库目录运行 `sudo bash subscription.sh set` 或 `sudo bash subscription.sh update`。

### Web 管理界面
安装完成后，可通过以下地址访问管理界面：
```
http://服务器IP:9090/ui/
```

#### 多前端支持
项目支持两种前端界面，可根据需求选择：

**MetaCubeXD (默认)**
- 官方维护，功能完整
- 稳定可靠，兼容性好
- 适合生产环境使用

**Zashboard**
- 现代化设计，界面美观
- 移动端友好，响应式布局
- 基于 Vue 3，性能优秀

#### 前端管理命令
```bash
# 查看当前前端信息
sudo clashfrontend info

# 切换到 MetaCubeXD
sudo clashfrontend switch metacubexd

# 切换到 Zashboard
sudo clashfrontend switch zashboard

# 交互式前端选择
sudo clashfrontend
```

## 技术架构

### 组件说明
- **Mihomo**: 核心代理引擎，基于 Clash Meta
- **前端界面**: 支持 MetaCubeXD 和 Zashboard 两种选择
- **安装脚本**: 自动化部署工具
- **前端管理器**: 支持前端切换和管理

### 安装包下载
核心安装包通过 GitHub API 查询，首次安装所选前端从对应仓库的最新 Release 下载。安装脚本会重试临时网络错误，并在解压成功后更新本地文件。

## 故障排除

### 常见问题

**安装失败**
- 检查网络连接
- 确认系统权限（需要 root）
- 查看错误日志

**服务无法启动**
```bash
# 查看服务状态
systemctl status mihomo

# 查看详细日志
journalctl -u mihomo -f
```

**端口冲突**
- 检查端口占用情况
- 修改配置文件中的端口设置

### 卸载方法

**方法一：使用便捷命令（推荐）**
```bash
sudo clashuninstall
```

**方法二：直接运行卸载脚本**
```bash
# 在线卸载
curl -fsSL https://raw.githubusercontent.com/jwcloverain/mihomo-for-linux-install/master/uninstall.sh | sudo bash

# 本地卸载（如果已下载）
sudo bash uninstall.sh
```

**方法三：手动卸载**
```bash
# 停止并禁用服务
sudo systemctl stop mihomo
sudo systemctl disable mihomo

# 删除文件和目录
sudo rm -rf /etc/mihomo
sudo rm -f /etc/systemd/system/mihomo.service
sudo rm -f /usr/local/bin/clash*

# 清理配置
sudo sed -i '/clash_control\.sh/d' /etc/bashrc
sudo systemctl daemon-reload
```

**注意事项：**
- 卸载前会要求确认，避免误操作
- 自动清理所有相关文件和配置
- 卸载后需要重启终端以清理环境变量

## 法律声明

### 使用条款
- 本项目仅供技术学习和研究目的使用
- 用户必须遵守所在国家和地区的相关法律法规
- 禁止用于任何违法违规活动

### 免责声明
- 软件按"现状"提供，不提供任何保证
- 用户使用风险自担
- 详细条款请参阅 [DISCLAIMER.md](DISCLAIMER.md)

## 开源协议

本项目采用 MIT 协议开源，详见 [LICENSE](LICENSE) 文件。

## 贡献指南

欢迎提交 Issue 和 Pull Request 来改进项目。

### 开发环境
- Bash 4.0+
- Git
- 基本的 Linux 系统管理知识

### 提交规范
- 使用清晰的提交信息
- 遵循现有的代码风格
- 添加必要的测试和文档

## 版本历史

- **v2.2.0** - 镜像加速优化，提升下载稳定性
- **v2.1.0** - 功能增强，完善便捷命令
- **v2.0.0** - 重构版本，多架构支持

详细更新日志请参阅 [CHANGELOG.md](CHANGELOG.md)

## 相关项目

- [Mihomo](https://github.com/MetaCubeX/mihomo) - 核心代理引擎
- [MetaCubeXD](https://github.com/MetaCubeX/metacubexd) - Web 管理界面 (默认)
- [Zashboard](https://github.com/Zephyruso/zashboard) - 现代化 Web 管理界面

---

**注意**: 请确保在合法合规的前提下使用本项目。
