#!/usr/bin/env bash
# Disposable GitHub-hosted Ubuntu runner only. Do not use on an existing machine.
set -euo pipefail
[[ ${RUNNER_ENVIRONMENT:-} == github-hosted && ${RUNNER_ARCH:-} == X64 ]]
test -c /dev/kvm
lscpu | grep -E '^Model name|^Virtualization|Hypervisor vendor' || true
if lscpu | grep -Eq 'AMD EPYC 9V(45|74)' && [[ "$(uname -r)" == 7.0.*-azure ]]; then
  echo '::error::v0.9.1 could not create the guest CPUID table on this hosted CPU/kernel pairing. Use another KVM runner.'
  exit 1
fi
test ! -e /data/cubelet
printf 'Linux %s, /dev/kvm present\n' "$(uname -r)"
df -h /
sudo apt-get -qq update
sudo apt-get -qq install -y qemu-utils xfsprogs btrfs-progs dnsutils iptables iproute2 libvirt-clients mkcert jq >/dev/null
cd "$RUNNER_TEMP"
truncate -s 64G as-test.xfs
sudo mkfs.xfs -q -m reflink=1 as-test.xfs
sudo mkdir -p /data/cubelet
sudo mount -o loop,prjquota as-test.xfs /data/cubelet
mountpoint -q /sys/fs/bpf || sudo mount -t bpf bpf /sys/fs/bpf
df -hT /data/cubelet
bundle=cube-sandbox-one-click-v0.9.1-amd64.tar.gz
curl --retry 4 -fsSL "https://github.com/TencentCloud/CubeSandbox/releases/download/v0.9.1/$bundle" -o "$bundle"
echo "930c24977cd4e14b18a194b81386dc4b8cb606c3546bad41132201d77733a05a  $bundle" | sha256sum --check
mkdir cube-install
tar xzf "$bundle" --strip-components=1 -C cube-install
cd cube-install
sudo bash -eu <<'ROOT'
umask 077
mkdir -p /etc/cubesandbox/lifecycle
cd /etc/cubesandbox/lifecycle
printf 'CUBE_PROXY_ADMIN_TOKEN=%s\n' "$(openssl rand -hex 32)" >cubemaster.env
cp cubemaster.env cube-proxy.env
echo CUBE_IDLE_MASTER_ADDR=127.0.0.1:8089 >>cube-proxy.env
ROOT
proxy=ghcr.io/tencentcloud/cube-proxy:v0.9.1
if ! docker pull -q "$proxy"; then
  proxy=cube-sandbox-int.tencentcloudcr.com/cube-sandbox/cube-proxy:v0.9.1
  docker pull -q "$proxy"
fi
cat > .env <<SETTINGS
CUBE_SANDBOX_CUBE_PROXY_IMAGE=$proxy
CUBE_PVM_ENABLE=0
CUBE_ARTIFACT_STORE_BACKEND=fs
CUBE_OPS_STORE_BACKEND=fs
CUBE_SANDBOX_MINIO_ENABLED=0
CUBE_SANDBOX_MYSQL_IMAGE=mysql:8.0
CUBE_SANDBOX_REDIS_IMAGE=redis:7-alpine
CUBE_PROXY_COREDNS_IMAGE=coredns/coredns:1.14.2
ONE_CLICK_ASSUME_YES=1
ONE_CLICK_ENABLE_OBSERVABILITY=0
ONE_CLICK_ENABLE_JFS=0
ONE_CLICK_ENABLE_CUBESTOR=0
WEB_UI_ENABLE=0
SETTINGS
if ! sudo timeout 420 bash install.sh >../setup.log 2>&1; then
  grep -Ei 'error|fail|timeout|missing|unavailable|denied' ../setup.log | grep -Eiv 'auth|pass|secret|key|token|credential|DSN|Bearer|[[:alnum:]]{30,}' | cut -c1-180 | tail -12 || :
  sudo systemctl list-units --failed --no-pager
  exit 1
fi
sudo systemctl list-units --no-pager --state=running --type=service 'cube-sandbox-*' | awk '/^cube-sandbox-/ {print $1,$4}'
cli=$(command -v cubemastercli || sudo find /usr/local/services -type f -name cubemastercli -print -quit)
test -x "$cli"
img=cube-sandbox-int.tencentcloudcr.com/cube-sandbox/sandbox-code:latest
echo "Creating template from $img"
for i in {1..30}; do
  if sudo timeout 850 "$cli" tpl create-from-image --image "$img" --writable-layer-size 1G --expose-port 49999 --expose-port 49983 --probe 49999 >../template.log 2>&1; then
    break
  fi
  if grep -q 'no healthy nodes available for template creation' ../template.log && ! grep -q 'job_id=' ../template.log; then
    sleep 4
  else
    grep -Ei 'error|timeout|failed|invalid|refused' ../template.log | grep -Eiv 'token|pass|key|secret|auth|credential|DSN|[[:alnum:]]{40,}' | cut -c1-1200 | tail -5 || :
    sudo journalctl -k --no-pager -n 180 | grep -Ei 'kvm|virtualization' | tail -8 || true
    sudo systemctl is-active cube-sandbox-cubelet || true
    exit 1
  fi
done
tpl=$(sed -nE 's/.*template image job succeeded template_id=([a-zA-Z0-9_-]+).*/\1/p' ../template.log | tail -1)
test -n "$tpl" || { echo "Template did not become ready."; exit 1; }
echo "CubeSandbox v0.9.1 · template READY (${tpl:0:5}…) · envd :49983"
echo "CUBE_TEMPLATE_ID=$tpl" >>"$GITHUB_ENV"
