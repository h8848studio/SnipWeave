"""Standalone macOS gate. Run from repository root. Exit 75 means defer."""
import os
import re
import shlex
import subprocess as sp
import sys
import time
from pathlib import Path

PROJECT = "SnipWeave"
SSH = ['/usr/bin/ssh', '-T', '-oBatchMode=yes', '-oConnectTimeout=5',
       '-oConnectionAttempts=1', '-oStrictHostKeyChecking=yes', 'mba']
# Only fixed, read-only commands go to the probe host. Last top reading
# measures a one-second interval, unlike the first reading since boot.
PROBE = """
set -eo pipefail
export LC_ALL=C
sw_vers -productVersion
uname -m
for i in 1 2 3; do
  start=$(date +%s)
  date '+%F %T %z'
  top -l 2 -s 1 -n 0 | awk '/CPU usage:/ {idle=$(NF-1); n++} END {if(n!=2) exit 1; print idle}'
  sysctl -n hw.logicalcpu vm.loadavg kern.memorystatus_vm_pressure_level vm.swapusage
  delay=$((start+5-$(date +%s)))
  if (( i < 3 && delay > 0 )); then sleep "$delay"; fi
done
"""
PRESSURE = {1: '正常', 2: '警告', 4: '严重'}
ERRORS = (OSError, sp.SubprocessError, ValueError, IndexError, KeyError)


def log(message):
    print(message, file=sys.stderr, flush=True)


def read(args, timeout=6):
    return sp.check_output(args, text=True, timeout=timeout, stderr=sp.DEVNULL).strip()


def parse(lines):
    stamp, idle, cores, loads, pressure, swap = lines
    time.strptime(stamp, '%Y-%m-%d %H:%M:%S %z')
    if not idle.endswith('%'):
        raise ValueError()
    cpu = round(100 - float(idle[:-1]), 2)
    cores, load, pressure = int(cores), float(loads.split()[1]), int(pressure)
    used, unit = re.findall(r'used\s*=\s*([\d.]+)([KMGT])', swap)[0]
    if not (0 <= cpu <= 100 and cores > 0 and 0 <= load < float('inf') and pressure in PRESSURE):
        raise ValueError()
    return stamp, cpu, cores, load, pressure, float(used)*1024**('KMGT'.index(unit)-1)


def probe(remote):
    name = 'MBA' if remote else '本机'
    log(f'{name} {time.strftime("%F %T")}: 采样 3 次，间隔 5 秒')
    try:
        args = ['/bin/bash', '-c', PROBE]
        if remote:
            args = SSH + [shlex.join(args)]
        version, arch, *lines = read(args, 25).splitlines()
        if not re.fullmatch(r'[0-9.]+', version) or arch != 'arm64':
            raise ValueError()
        log(f'{name} macOS {version} arm64')
        if remote and not version.startswith('15.'):
            log('MBA 系统不是 macOS 15')
            return None
        if len(lines) != 18:
            raise ValueError()
        samples = [parse(lines[i:i+6]) for i in range(0, 18, 6)]
        for stamp, cpu, cores, load, pressure, swap in samples:
            log(f'{stamp} CPU {cpu}% 负载1m {load}/{cores}核 内存压力{PRESSURE[pressure]} Swap {swap:.1f} MiB')
        log(f'Swap 变化 {samples[-1][-1]-samples[0][-1]:+.1f} MiB')
        return samples
    except ERRORS as exc:
        log(f'{name} 无法可靠采样 ({type(exc).__name__})，指标未知')
        return None


def busy(samples):
    return sum(cpu >= 85 or load >= cores or pressure >= 2
               for _, cpu, cores, load, pressure, _ in samples) >= 2


def groups(rows):
    apps = {}
    for row in rows.splitlines():
        parts = row.split(None, 2)
        if len(parts) != 3:
            continue
        cpu, rss, path = parts
        app = re.search(r'(?:^|/)([^/]+)\.app/', path)
        name = app[1] if app else Path(path).name.split(':')[0]
        name = re.sub(r'[^\w .()+-]', '_', name)[:64]
        stats = apps.setdefault(name, [0, 0, 0])
        stats[0] += float(cpu)
        stats[1] += int(rss)
        stats[2] += 1
    return apps


def report():
    try:
        apps = groups(read(['/bin/ps', '-axo', 'pcpu=,rss=,comm=']))
        if not apps:
            raise ValueError()
        for index, label in enumerate(['CPU (100%=一核)', '内存 RSS']):
            log(f'ps {label} 前三：')
            for name, (cpu, rss, count) in sorted(apps.items(), key=lambda pair: -pair[1][index])[:3]:
                log(f'  {name}: {cpu:.1f}% / {rss/1024:.0f} MiB / {count} 个进程')
    except ERRORS:
        log('无法读取 ps，应用占用未知。')
    log('可能有并行计算或多进程内存竞争。瞬时排名不能确定根因，RSS 可能重复计算共享页。')
    log('请等待任务结束或检查上述应用，确认后手动重跑。不会关闭应用或自动重试。')


def approved():
    # An explicit reviewed commit, not a branch name. Never send local sources.
    sha = os.getenv('WEAVE_APPROVED_SHA', '')
    if not re.fullmatch('[0-9a-f]{40}', sha):
        return False
    try:
        if read(['git', 'rev-parse', 'HEAD']) != sha or read(['git', 'status', '--porcelain']):
            return False
        main = read(['git', '-c', 'credential.interactive=false', 'ls-remote',
                     'https://github.com/h8848studio/SnipWeave.git', 'refs/heads/main'])
        if main.split()[0] != sha:
            return False
        return read(SSH + [f'cd ~/weave-ci/{PROJECT} && xcrun -f swiftc >/dev/null && git rev-parse HEAD']) == sha
    except ERRORS:
        return False


def compile_check(remote):
    # Same unsigned compile/link on either host. No signing keys or GUI.
    inputs = '-swift-version 5 "${sources[@]}"'
    script = """set -euo pipefail
mkdir -p build
work=$(mktemp -d "$PWD/build/compat.XXXXXXXX")
echo "compat: $work"
"""
    if remote:
        sha = os.environ['WEAVE_APPROVED_SHA']
        script = f'cd ~/weave-ci/{PROJECT} || exit 1\n' + script
        script += f'git archive {sha} Sources Scripts/sources.sh | tar -xf - -C "$work"\ncd "$work"\n'
    script += 'source Scripts/sources.sh\n'
    script += f'swiftc -target arm64-apple-macos14.0 -module-cache-path "$work/cache" {inputs} -o "$work/{PROJECT}"'
    args = ['/bin/bash', '-c', script]
    return sp.call(SSH + [shlex.join(args)] if remote else args)


def run(compat):
    if compat:
        reason = 'CI 不使用 SSH'
        if not (os.getenv('CI') or os.getenv('GITHUB_ACTIONS')):
            samples = probe(True)
            if not samples:
                reason = 'MBA 不可用或环境不符'
            elif busy(samples):
                reason = 'MBA 高负载'
            elif approved():
                log('MBA 已授权，执行兼容性编译')
                return compile_check(True)
            else:
                reason = '缺少审核授权、版本不一致或 MBA 未就绪'
        log(f'{reason}，回退到本机；MBA macOS 15 未验证')
    samples = probe(False)
    if not samples or busy(samples):
        # CI alone also matches private machines. Only GitHub-hosted runners opt out.
        if os.getenv('GITHUB_ACTIONS') == 'true' and os.getenv('RUNNER_ENVIRONMENT') == 'github-hosted':
            log('GitHub 托管运行器：' + ('高负载' if samples else '采样状态未知') + '，仅记录，继续构建')
            return compile_check(False) if compat else 0
        log('暂停构建：本机' + ('高负载' if samples else '状态未知'))
        report()
        return 75
    log('本机负载正常，允许构建')
    return compile_check(False) if compat else 0


if __name__ == '__main__':
    sys.exit(run(sys.argv[1:] == ['--compat']))
