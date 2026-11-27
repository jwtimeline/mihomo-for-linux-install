#!/bin/bash

set -euo pipefail
umask 077

readonly MIHOMO_DIR=/etc/mihomo
readonly CONFIG_FILE="$MIHOMO_DIR/config.yaml"
readonly SUBSCRIPTION_FILE="$MIHOMO_DIR/subscription.url"

fail() {
    printf '错误：%s\n' "$*" >&2
    exit 1
}

show_usage() {
    printf '%s\n' '用法：' \
        '  sudo clashsub set     输入并导入新的订阅链接' \
        '  sudo clashsub update  使用已保存的链接更新配置'
}

main() {
    local action=${1:-update} url mihomo="$MIHOMO_DIR/mihomo" was_active=false applied=true
    local proxy_key='proxies|proxy-providers'
    if [[ $# -gt 1 ]]; then
        show_usage >&2
        exit 2
    fi
    case "$action" in
        set|update) ;;
        -h|--help) show_usage; return ;;
        *) show_usage >&2; exit 2 ;;
    esac

    [[ $EUID -eq 0 ]] || fail '请使用 sudo 运行此命令'
    if [[ ! -x "$mihomo" ]]; then
        mihomo=/opt/mihomo/mihomo
    fi
    [[ -x "$mihomo" && -d "$MIHOMO_DIR" ]] || fail '请先安装 Mihomo'
    command -v curl >/dev/null && command -v flock >/dev/null || fail '需要 curl 和 flock'
    systemctl show-environment >/dev/null 2>&1 || fail '此命令需要正在运行的 systemd'

    exec 9>/run/lock/mihomo-install.lock
    flock -n 9 || fail '另一个 Mihomo 安装、卸载或更新任务正在运行'

    case "$action" in
        set)
            if ! { exec 3<>/dev/tty; } 2>/dev/null; then
                fail '请在交互终端中运行 set'
            fi
            printf '请输入 Clash/Mihomo 订阅链接（输入隐藏） ' >&3
            if ! IFS= read -rs url <&3; then
                printf '\n' >&3
                fail '未读取到订阅链接'
            fi
            printf '\n' >&3
            exec 3>&-
            ;;
        update)
            [[ -f "$SUBSCRIPTION_FILE" ]] || fail '请先执行 sudo clashsub set'
            IFS= read -r url < "$SUBSCRIPTION_FILE" || fail '无法读取已保存的订阅链接'
            ;;
    esac

    # 使用 curl 的标准输入传递 URL，避免订阅凭据出现在命令行参数中。
    [[ "$url" =~ ^https?://[^[:space:][:cntrl:]]+$ && "$url" != *'"'* && "$url" != *'\'* ]] ||
        fail '请输入有效的 HTTP 或 HTTPS 订阅链接'

    stage=$(mktemp -d "$MIHOMO_DIR/.subscription.XXXXXX")
    trap 'rm -rf -- "$stage"' EXIT

    printf '正在下载订阅配置…\n'
    printf 'url = "%s"\n' "$url" |
        curl -q -fsL --globoff --proto '=http,https' --proto-redir '=http,https' \
            --connect-timeout 10 --max-time 120 --retry 2 --user-agent 'Clash.Meta' \
            --output "$stage/config.yaml" --config - ||
        fail '订阅下载失败，请检查网络和链接是否有效'

    # Mihomo 可以接受空配置，先检查订阅是否包含节点或代理集合。
    grep -Eq "^(($proxy_key)|\"($proxy_key)\"|'($proxy_key)')[[:blank:]]*:" "$stage/config.yaml" ||
        fail '订阅应返回包含 proxies 或 proxy-providers 的 Clash/Mihomo YAML'
    "$mihomo" -t -d "$MIHOMO_DIR" -f "$stage/config.yaml" >/dev/null 2>&1 ||
        fail 'Mihomo 配置校验失败，请检查订阅内容'

    if systemctl is-active --quiet mihomo.service; then
        was_active=true
    fi
    if [[ -f "$CONFIG_FILE" ]]; then
        cp -pP -- "$CONFIG_FILE" "$stage/previous.yaml"
        install -m 600 "$CONFIG_FILE" "$stage/backup.yaml"
        mv -fT -- "$stage/backup.yaml" "$CONFIG_FILE.bak"
    fi
    if [[ "$action" == set ]]; then
        printf '%s\n' "$url" > "$stage/subscription.url"
    fi

    chmod 600 "$stage/config.yaml"
    mv -fT -- "$stage/config.yaml" "$CONFIG_FILE"
    if "$was_active" && ! systemctl restart mihomo.service; then
        applied=false
    fi
    if "$applied" && [[ "$action" == set ]] &&
        ! mv -fT -- "$stage/subscription.url" "$SUBSCRIPTION_FILE"; then
        applied=false
    fi
    if ! "$applied"; then
        if [[ -e "$stage/previous.yaml" || -L "$stage/previous.yaml" ]]; then
            mv -fT -- "$stage/previous.yaml" "$CONFIG_FILE"
        else
            rm -f -- "$CONFIG_FILE"
        fi
        if "$was_active" && ! systemctl restart mihomo.service; then
            fail '已恢复原配置，服务启动失败。请执行 systemctl status mihomo 查看状态'
        fi
        fail '应用订阅失败，已恢复原配置'
    fi

    printf '订阅已更新到 %s。\n' "$CONFIG_FILE"
}

main "$@"
