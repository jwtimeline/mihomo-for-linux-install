#!/bin/bash

set -euo pipefail

readonly MIHOMO_DIR=/etc/mihomo
readonly SERVICE_FILE=/etc/systemd/system/mihomo.service
readonly PROJECT_RAW=https://raw.githubusercontent.com/jwcloverain/mihomo-for-linux-install/master

fail() {
    printf '错误：%s\n' "$*" >&2
    exit 1
}

prompt() {
    local answer
    if { exec 3<>/dev/tty; } 2>/dev/null; then
        printf '%s' "$1" >&3
        if read -r answer <&3; then
            printf '%s\n' "$answer"
        fi
        exec 3>&-
    fi
}

github_get() {
    curl -fsSL --proto '=https' --proto-redir '=https' \
        --connect-timeout 10 --max-time 180 --retry 2 "$@"
}

download_mihomo() {
    local stage=$1 arch=$2
    local release tag url
    release=$(github_get https://api.github.com/repos/MetaCubeX/mihomo/releases/latest) ||
        fail '无法获取 Mihomo 最新 Release，请检查到 GitHub 的连接'
    tag=$(jq -er '.tag_name | strings | select(length > 0)' <<< "$release") ||
        fail 'Mihomo Release 缺少版本标签'

    url=$(jq -er --arg arch "$arch" --arg tag "$tag" '
        .assets as $assets
        | (if $arch == "amd64" then ["amd64-v1", "amd64-compatible"]
           else [$arch] end)
        | map(. as $variant | $assets[] | select(.name == "mihomo-linux-\($variant)-\($tag).gz"))
        | first | .browser_download_url | strings
        | select(startswith("https://github.com/MetaCubeX/mihomo/releases/download/"))
    ' <<< "$release") || fail "Mihomo $tag 没有适用于 $arch 的安装包"

    printf '正在下载 Mihomo %s（%s）…\n' "$tag" "$arch"
    github_get -o "$stage/mihomo.gz" "$url" || fail 'Mihomo 下载失败'
    gzip -dc "$stage/mihomo.gz" > "$stage/mihomo" || fail 'Mihomo 安装包解压失败'
    [[ -s "$stage/mihomo" ]] || fail 'Mihomo 可执行文件为空'
    chmod 755 "$stage/mihomo"
    "$stage/mihomo" -v || fail '下载的 Mihomo 无法在当前系统运行'
}

download_frontend() {
    local stage=$1 frontend=$2
    local roots
    mkdir "$stage/web"

    case "$frontend" in
        metacubexd)
            github_get -o "$stage/ui.tgz" \
                https://github.com/MetaCubeX/metacubexd/releases/latest/download/compressed-dist.tgz ||
                fail 'MetaCubeXD 下载失败'
            tar -xzf "$stage/ui.tgz" --no-same-owner --no-same-permissions -C "$stage/web"
            ;;
        zashboard)
            github_get -o "$stage/ui.zip" \
                https://github.com/Zephyruso/zashboard/releases/latest/download/dist-cdn-fonts.zip ||
                fail 'Zashboard 下载失败'
            unzip -q "$stage/ui.zip" -d "$stage/web"
            ;;
    esac

    # Release 包可能在根目录或 dist 子目录中包含网页入口。
    if [[ -f "$stage/web/index.html" ]]; then
        mv -T "$stage/web" "$stage/ui"
    else
        roots=("$stage/web"/*/index.html)
        [[ ${#roots[@]} -eq 1 && -f "${roots[0]}" ]] || fail '前端安装包缺少 index.html'
        mv -T "${roots[0]%/index.html}" "$stage/ui"
    fi
    printf '%s\n' "$frontend" > "$stage/ui/.frontend_info"
    printf '%s latest\n' "$frontend" > "$stage/ui/.frontend_version"
}

ensure_dependencies() {
    local command package
    local missing=() packages=()
    for command in curl jq gzip tar unzip flock; do
        if ! command -v "$command" >/dev/null; then
            package=$command
            [[ "$command" != flock ]] || package=util-linux
            missing+=("$command")
            packages+=("$package")
        fi
    done
    [[ ${#missing[@]} -gt 0 ]] || return 0

    if command -v apt-get >/dev/null; then
        apt-get update
        apt-get install -y "${packages[@]}"
    elif command -v dnf >/dev/null; then
        dnf install -y "${packages[@]}"
    elif command -v yum >/dev/null; then
        yum install -y "${packages[@]}"
    else
        fail "缺少依赖：${missing[*]}。请用系统包管理器安装后重试"
    fi
}

stage_project_files() {
    local stage=$1 source_dir=$2 file
    for file in uninstall.sh frontend_manager.sh subscription.sh resources.conf; do
        if [[ -n "$source_dir" && -f "$source_dir/$file" ]]; then
            cp "$source_dir/$file" "$stage/$file"
        else
            github_get -o "$stage/$file" "$PROJECT_RAW/$file" || fail "下载 $file 失败"
        fi
        bash -n "$stage/$file" || fail "$file 的语法检查失败"
    done
}

write_default_config() {
    cat > "$1" <<'EOF'
port: 7890
socks-port: 7891
allow-lan: true
mode: rule
log-level: info
external-controller: 0.0.0.0:9090
external-ui: ui

dns:
  enable: true
  listen: 0.0.0.0:53
  nameserver:
    - 8.8.8.8
    - 1.1.1.1

proxies: []

proxy-groups:
  - name: PROXY
    type: select
    proxies:
      - DIRECT

rules:
  - DOMAIN-SUFFIX,local,DIRECT
  - IP-CIDR,127.0.0.0/8,DIRECT
  - IP-CIDR,172.16.0.0/12,DIRECT
  - IP-CIDR,192.168.0.0/16,DIRECT
  - IP-CIDR,10.0.0.0/8,DIRECT
  - MATCH,PROXY
EOF
}

install_service() {
    cat > "$SERVICE_FILE" <<'EOF'
[Unit]
Description=Mihomo Service
After=network.target

[Service]
Type=simple
Restart=on-failure
RestartSec=5s
WorkingDirectory=/etc/mihomo
ExecStart=/etc/mihomo/mihomo -d /etc/mihomo
ExecReload=/bin/kill -HUP $MAINPID

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable mihomo
    systemctl restart mihomo
}

install_commands() {
    local stage=$1 name
    cat > "$stage/clash-command" <<'EOF'
#!/bin/bash
case "${0##*/}" in
    clashon) exec systemctl start mihomo ;;
    clashoff) exec systemctl stop mihomo ;;
    clashstatus) exec systemctl status mihomo --no-pager ;;
    clashlog) exec journalctl -u mihomo -f ;;
    clashrestart) exec systemctl restart mihomo ;;
    clashui) printf 'Web 管理界面：http://%s:9090/ui/\n' "$(hostname)" ;;
    clashuninstall) exec bash /etc/mihomo/uninstall.sh "$@" ;;
    clashfrontend) exec bash /etc/mihomo/frontend_manager.sh "$@" ;;
    clashsub) exec bash /etc/mihomo/subscription.sh "$@" ;;
esac
EOF
    for name in clash{on,off,status,log,restart,ui,uninstall,frontend,sub}; do
        install -m 755 "$stage/clash-command" "/usr/local/bin/$name"
    done
}

main() {
    local arch frontend= source_dir= choice file backup
    [[ $EUID -eq 0 ]] || fail '请使用 sudo bash install.sh 运行'
    [[ $(uname -s) == Linux ]] || fail '此脚本需要 Linux 和 systemd'

    case $(uname -m) in
        x86_64) arch=amd64 ;;
        aarch64|arm64) arch=arm64 ;;
        armv7l) arch=armv7 ;;
        *) fail "不支持的架构：$(uname -m)" ;;
    esac

    command -v systemctl >/dev/null && systemctl show-environment >/dev/null 2>&1 ||
        fail '此脚本需要正在运行的 systemd'
    ensure_dependencies
    exec 9>/run/lock/mihomo-install.lock
    flock -n 9 || fail '另一个 Mihomo 安装任务正在运行'

    if [[ -e "$MIHOMO_DIR/config.yaml" || -f "$MIHOMO_DIR/mihomo" ||
          -f "$SERVICE_FILE" || -f /opt/mihomo/mihomo ]]; then
        choice=$(prompt '已检测到 Mihomo，更新核心并保留现有配置和前端？[y/N] ')
        if [[ "$choice" != [yY] ]]; then
            printf '已取消安装。\n'
            return
        fi
    fi

    if [[ ! -f "$MIHOMO_DIR/ui/index.html" ]]; then
        choice=$(prompt '请选择前端（1 为 MetaCubeXD，2 为 Zashboard）[1] ')
        case "$choice" in
            ''|1) frontend=metacubexd ;;
            2) frontend=zashboard ;;
            *) fail '请选择 1 或 2' ;;
        esac
    fi

    if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
        source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    fi

    mkdir -p "$MIHOMO_DIR"
    stage=$(mktemp -d "$MIHOMO_DIR/.install.XXXXXX")
    trap 'rm -rf -- "$stage"' EXIT

    download_mihomo "$stage" "$arch"
    if [[ -n "$frontend" ]]; then
        download_frontend "$stage" "$frontend"
    fi
    stage_project_files "$stage" "$source_dir"

    if [[ ! -e "$MIHOMO_DIR/config.yaml" ]]; then
        write_default_config "$stage/config.yaml"
        install -m 644 "$stage/config.yaml" "$MIHOMO_DIR/config.yaml"
    fi
    if [[ -n "$frontend" ]]; then
        if [[ -e "$MIHOMO_DIR/ui" || -L "$MIHOMO_DIR/ui" ]]; then
            # 保留旧安装留下的前端目录，以便手动恢复。
            backup=$(mktemp -d "$MIHOMO_DIR/ui.backup.XXXXXX")
            mv -T "$MIHOMO_DIR/ui" "$backup/ui"
        fi
        mv -T "$stage/ui" "$MIHOMO_DIR/ui"
    fi
    for file in uninstall.sh frontend_manager.sh subscription.sh; do
        install -m 644 "$stage/$file" "$MIHOMO_DIR/$file"
    done
    if [[ ! -e "$MIHOMO_DIR/resources.conf" ]]; then
        install -m 644 "$stage/resources.conf" "$MIHOMO_DIR/resources.conf"
    fi
    install_commands "$stage"
    mv -fT "$stage/mihomo" "$MIHOMO_DIR/mihomo"
    install_service

    printf 'Mihomo 安装完成。使用 clashstatus 查看服务状态，使用 clashui 查看面板地址。\n'
}

main "$@"
