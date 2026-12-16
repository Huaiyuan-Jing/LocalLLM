#!/usr/bin/env bash
# One-time migration on desktop. Run as the desktop user, not via sudo.
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
host=$HOME/Nixos-Setup
source_dir=$HOME/.local/share/localllm/swift-trial
manifest=$repo/models/swift.sha256
models=/var/lib/localllm/models
swift=72da2b6d386b2f36be18bb654ea19bb9359760d9
draft=c5a9152602aa9af9165e518f1df3aa09688217fe
archive=$source_dir/grimoire-b70-v1.10.30.tar.gz
image=94ae0bb51d51a98854aca2420e84f4bd3baa6d5ab7dbc38bbeba2d0251ffd4a2
old_image=22184ba550183489960bc27443dbc2ea2d783a1d8b4009b532284b444fdc2318
old_main=$models/75250730d420e2bfe6abe0e311fd7f9ee3ec60ce
old_draft=$models/05fc7491dd1ab70dc90ae0e1e43dbf068bf935e4
podman=/run/current-system/sw/bin/podman

fail() { echo "$*" >&2; exit 1; }
check_files() {
    local kind=$1 dir=$2
    (cd "$dir" && grep -F "  $kind/" "$manifest" | sha256sum --strict --quiet -c -)
}
check_archive() {
    printf '%s  %s\n' a38cda3214529ff16cf7b98a0c7a0c49ed501972a52c5d1bdf11272349e3387a "$archive" |
        sha256sum --check --quiet
}

stage() {
    local kind=$1 rev=$2
    if [[ -d $models/$rev ]]; then
        check_files "$kind" "$models/$rev"
        return
    fi
    echo "发布并校验 $kind 快照…"
    (
        tmp=$(sudo mktemp -d "$models/.swift-stage-XXXXXXXX")
        trap 'sudo rm -rf --one-file-system -- "$tmp"' EXIT
        sudo mkdir "$tmp/$kind"
        local files=()
        while read -r _ file; do
            [[ $file == "$kind/"* ]] || continue
            [[ -f $source_dir/$file && ! -L $source_dir/$file ]] || fail "缺少 $file"
            files+=("$source_dir/$file")
        done < "$manifest"
        sudo cp --reflink=auto --no-dereference -- "${files[@]}" "$tmp/$kind/"
        # mktemp's directory is private to root; expand paths as root too.
        sudo find "$tmp/$kind" -type f -exec chmod 0444 '{}' +
        sudo chmod 0555 "$tmp/$kind" "$tmp"
        check_files "$kind" "$tmp"
        sudo mv -T -- "$tmp" "$models/$rev"
        trap - EXIT
    )
}

verify() {
    echo "等待 Swift 服务就绪并验证 B70、DFlash2、推理和内存限制…"
    local deadline=$((SECONDS+180)) pid cg
    until curl --noproxy '*' -fs --max-time 4 http://127.0.0.1:8080/v1/models |
        jq -e '.data[] | select(.id=="qwen4-35b-a3b" and .build=="swift128-stagewin"
          and .drafter=="dflash2" and .slots==4 and .max_model_len==524288 and .kv_pool_tokens==524288
          and .devices[0].pci=="0000:03:00.0")' >/dev/null; do
        if (( SECONDS >= deadline )); then
            sudo journalctl -u localllm.service -n 24 --no-pager
            fail "Swift 未就绪；旧文件尚未清理。"
        fi
        sleep 2
    done
    systemctl is-active --quiet localllm.service
    [[ $(ss -H -ltn 'sport = :8080' | awk '{print $4}') == 127.0.0.1:8080 ]] ||
        fail '8080 监听地址不符合预期。'
    sudo "$podman" inspect localllm-swift | jq -e --arg image "$image" '
        .[0] | .State.Running and ((.Image|ltrimstr("sha256:"))==$image)
          and (.Config.Env|index("XEN_PLE_RAM=0")!=null)
          and (.Config.Env|index("GRIMOIRE_QWEN4_PLE_RAM=0")!=null)' >/dev/null
    pid=$(sudo "$podman" inspect -f '{{.State.Pid}}' localllm-swift)
    cg=/sys/fs/cgroup$(sudo awk -F: '$1=="0"{print $3}' "/proc/$pid/cgroup")
    [[ $cg == /sys/fs/cgroup/localllm.slice/* && $(<"$cg/memory.max") == 17179869184 &&
        $(<"$cg/memory.swap.max") == 0 ]] || fail "容器资源限制未生效：$cg"
    curl --noproxy '*' -fsS --max-time 90 http://127.0.0.1:8080/v1/chat/completions \
        -H 'Content-Type: application/json' \
        -d '{"model":"qwen4-35b-a3b","messages":[{"role":"user","content":"Answer only with the value of 37 + 28."}],"temperature":0,"max_tokens":512}' |
        jq -e '.choices[0].message.content | test("(^|[^0-9])65([^0-9]|$)")' >/dev/null
    echo "Swift 推理通过：127.0.0.1:8080，四并发，16 GiB，禁用容器 swap。"
}

[[ $EUID != 0 && $(hostname -s) == desktop ]] || fail '请在 desktop 上以普通用户运行。'
[[ $# == 0 || ( $# == 1 && $1 == --check ) ]] || fail '用法：bash scripts/switch-swift.sh [--check]'
cmp "$repo/nixos/swift.nix" "$host/hosts/desktop/localllm-swift.nix"
printf '%s  %s\n' 6559e74f322a6aa682bde42f7c4687c8bb83f2da067c99e9005a38034d8be831 "$manifest" |
    sha256sum --check --quiet
[[ -c /dev/dri/by-path/pci-0000:03:00.0-card && -c /dev/dri/by-path/pci-0000:03:00.0-render ]] ||
    fail 'B70 设备不可用。'
echo '检查 NixOS 并构建 desktop…'
nix flake check --no-build --no-update-lock-file "$host"
system=$(nix build --no-link --print-out-paths --no-update-lock-file \
    "$host#nixosConfigurations.desktop.config.system.build.toplevel")
[[ -x $system/bin/switch-to-configuration ]] || fail '系统构建失败。'
jq_bin=$(nix build --no-link --print-out-paths --no-update-lock-file \
    "$host#nixosConfigurations.desktop.pkgs.jq^bin")
export PATH="$jq_bin/bin:$PATH"
jq --version
if [[ ${1:-} == --check ]]; then
    check_archive
    check_files swift "$source_dir"
    check_files draft "$source_dir"
    echo "预检完成：$system"
    exit 0
fi
if systemctl is-active --quiet nixos-rebuild-switch-to-configuration.service; then
    fail '另一次 NixOS 切换仍在进行，请稍后重试。'
fi
echo '请授权发布模型和激活服务（sudo / FIDO）。'
sudo -v
sudo install -d -m 0755 "$models"
stage swift "$swift"
stage draft "$draft"
if ! sudo "$podman" image exists "$image"; then
    echo '校验并导入系统 Podman 镜像…'
    check_archive
    sudo "$podman" load -i "$archive"
    sudo "$podman" image exists "$image"
fi

echo '临时激活 Swift，旧权重保留到正式切换和复测成功为止…'
sudo nixos-rebuild test --store-path "$system"
verify
echo '将 Swift 设为开机默认服务…'
sudo nixos-rebuild switch --store-path "$system"
[[ $(readlink -f /run/current-system) == "$system" &&
   $(readlink -f /nix/var/nix/profiles/system) == "$system" ]] || fail '系统版本尚未持久化。'
sudo systemctl restart localllm.service
verify

echo '清理旧主模型、旧草稿、原生服务缓存和旧推理镜像…'
sudo rm -rf --one-file-system -- "$old_main" "$old_draft" \
    /var/cache/localllm/prefix /var/cache/localllm/neo_compiler_cache
if "$podman" image exists "$old_image"; then "$podman" rmi "$old_image"; fi
if sudo "$podman" image exists "$old_image"; then sudo "$podman" rmi "$old_image"; fi
for old in "$old_main" "$old_draft" /var/cache/localllm/{prefix,neo_compiler_cache}; do
    [[ ! -e $old ]] || fail "尚未清理：$old"
done
sudo rmdir --ignore-fail-on-non-empty /var/cache/localllm 2>/dev/null || true
shopt -s nullglob
engines=(/nix/store/*-intel-arc-inference-server-{1.5.4,1.9.1}
         /nix/store/*-intel-inference-server-{1.5.4,1.9.1}-linux-x86_64.tar.gz)
if (( ${#engines[@]} )); then
    sudo nix store delete --skip-alive "${engines[@]}"
    for path in "${engines[@]}"; do
        if [[ -e $path ]]; then echo "仍由 Nix 引用：$path"; fi
    done
fi
echo '已切换至 Swift，旧模型和服务缓存已移除。'
