#!/usr/bin/env bash
# GitHub Actions 入口：通过 SSH 将静态文件直接同步到固定目录。
set -euo pipefail

for name in DEPLOY_HOST DEPLOY_USER DEPLOY_SSH_KEY DEPLOY_KNOWN_HOSTS GH_TOKEN GITHUB_REPOSITORY GITHUB_SHA RUNNER_TEMP; do
  [[ -n "${!name:-}" ]] || { printf '缺少配置：%s\n' "$name" >&2; exit 1; }
done
DEPLOY_PORT=${DEPLOY_PORT:-22}
# DEPLOY_HOST 由工作流注入，已通过上方的间接变量循环检查。
# shellcheck disable=SC2153
[[ "$DEPLOY_HOST" =~ ^[a-zA-Z0-9][a-zA-Z0-9.:-]*$ ]] || { printf 'DEPLOY_HOST 必须为主机名或 IP\n' >&2; exit 1; }
[[ "$DEPLOY_USER" =~ ^[a-z_][a-z0-9_-]*$ ]] || { printf 'DEPLOY_USER 无效\n' >&2; exit 1; }
if [[ ! "$DEPLOY_PORT" =~ ^[0-9]{1,5}$ ]] || (( 10#$DEPLOY_PORT < 1 || 10#$DEPLOY_PORT > 65535 )); then
  printf 'DEPLOY_PORT 无效\n' >&2
  exit 1
fi

dist=docs/.vitepress/dist
# 防止构建缺失时，将空目录同步过去并删除线上文件。
for file in index.html 404.html feed.xml; do
  [[ -s "$dist/$file" ]] || { printf '构建产物缺失：%s\n' "$file" >&2; exit 1; }
done
[[ -d "$dist/assets" ]] || { printf '构建产物缺少 assets\n' >&2; exit 1; }

# 通过工作流只读令牌查询分支，兼容私有仓库且无需持久化 Git 凭据。
latest_sha=$(gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/main" --jq '.object.sha')
if [[ "$latest_sha" != "$GITHUB_SHA" ]]; then
  printf '跳过旧提交，当前 main 已更新。\n'
  exit 0
fi

umask 077
ssh_dir=$(mktemp -d "$RUNNER_TEMP/blog-ssh.XXXXXX")
trap 'rm -f "$ssh_dir/key" "$ssh_dir/known_hosts"; rmdir "$ssh_dir"' EXIT
printf '%s\n' "$DEPLOY_SSH_KEY" | tr -d '\r' > "$ssh_dir/key"
printf '%s\n' "$DEPLOY_KNOWN_HOSTS" | tr -d '\r' > "$ssh_dir/known_hosts"
ssh_options=(-F /dev/null -i "$ssh_dir/key" -o "UserKnownHostsFile=$ssh_dir/known_hosts" -o GlobalKnownHostsFile=/dev/null -o StrictHostKeyChecking=yes -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=15)
printf -v remote_shell '%q ' ssh "${ssh_options[@]}" -p "$DEPLOY_PORT"
remote_host=$DEPLOY_HOST
[[ "$remote_host" != *:* ]] || remote_host="[$remote_host]"

# 服务端 rrsync 将 ./ 限定为 /home/ubuntu/blog；--delete 只清理此目录。
# 固定静态文件权限，避免 runner 或服务端 umask 导致 Caddy 无法读取。
rsync -rz --perms --chmod=D755,F644 --ignore-times --delete -e "$remote_shell" "$dist/" "$DEPLOY_USER@$remote_host:./"
printf '博客静态文件同步完成\n'
