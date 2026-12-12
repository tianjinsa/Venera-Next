"""Share a runner-sized parallelism budget and measure expensive CI commands.

Only standard-library modules are used, including on macOS and Windows runners.
This configures concurrency; it cannot make serial compilation or I/O use all CPUs.
"""

import argparse
import ctypes
from functools import lru_cache
import math
import os
from pathlib import Path
import subprocess
import sys
import threading
import time
import uuid

GIB = 1024 ** 3
CGROUP = Path("/sys/fs/cgroup")


def read_text(path):
    try:
        return path.read_text(encoding="utf-8").strip()
    except OSError:
        return ""


def positive_int(value):
    try:
        number = int(value)
        return number if number > 0 else None
    except (TypeError, ValueError):
        return None


def available_cpus(cgroup=CGROUP):
    counts = [os.cpu_count() or 1]
    if hasattr(os, "sched_getaffinity"):
        try:
            counts.append(len(os.sched_getaffinity(0)) or 1)
        except OSError:
            pass
    # GitHub's VMs expose all CPUs directly. Containers may additionally cap CPU
    # time; support the usual unified and legacy cgroup mounts as well.
    quota = read_text(cgroup / "cpu.max").split()
    if len(quota) != 2:
        quota = [read_text(cgroup / "cpu/cpu.cfs_quota_us"),
                 read_text(cgroup / "cpu/cpu.cfs_period_us")]
    amount, period = (positive_int(part) for part in quota)
    if amount and period:
        counts.append(math.ceil(amount / period))
    return max(1, min(counts))


def windows_memory():
    class MemoryStatus(ctypes.Structure):
        _fields_ = [("length", ctypes.c_uint32), ("load", ctypes.c_uint32),
                    *[(name, ctypes.c_uint64) for name in (
                        "total_physical", "available_physical", "total_page",
                        "available_page", "total_virtual", "available_virtual",
                        "available_extended")]]

    status = MemoryStatus()
    status.length = ctypes.sizeof(status)
    if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status)):
        return status.total_physical, status.available_physical
    return None


@lru_cache(maxsize=1)
def mac_host():
    # Hold one send right for the lifetime of this short-lived wrapper.
    lib = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
    return lib, lib.mach_host_self()


def mac_statistics(flavor, size):
    lib, port = mac_host()
    values = (ctypes.c_uint32 * size)()
    count = ctypes.c_uint32(size)
    if lib.host_statistics(port, flavor, values, ctypes.byref(count)) == 0:
        return values[:count.value]
    return None


def machine_cpu(proc=Path("/proc")):
    """Return cumulative (busy, total) ticks across the runner's CPUs."""
    if sys.platform == "win32":
        kernel32 = ctypes.windll.kernel32
        # GetSystemTimes is group-local on machines with >64 logical CPUs.
        kernel32.GetActiveProcessorGroupCount.restype = ctypes.c_ushort
        if kernel32.GetActiveProcessorGroupCount() != 1:
            return None
        idle, kernel, user = (ctypes.c_uint64() for _ in range(3))
        if not kernel32.GetSystemTimes(ctypes.byref(idle), ctypes.byref(kernel),
                                       ctypes.byref(user)):
            return None
        total = kernel.value + user.value  # Kernel time includes idle.
        return total - idle.value, total
    if sys.platform == "darwin":
        ticks = mac_statistics(3, 4)  # HOST_CPU_LOAD_INFO: user/system/idle/nice
        if ticks and len(ticks) == 4:
            return sum(ticks) - ticks[2], sum(ticks)
        return None
    with (proc / "stat").open(encoding="ascii") as stream:
        fields = stream.readline().split()
    if len(fields) < 6 or fields[0] != "cpu":
        return None
    # guest and guest_nice are already included in user and nice.
    ticks = [int(value) for value in fields[1:9]]
    total = sum(ticks)
    return total - ticks[3] - ticks[4], total  # idle and iowait


def machine_memory(proc=Path("/proc")):
    """Return physical (total, available) bytes, independent of job limits."""
    if sys.platform == "win32":
        return windows_memory()
    if sys.platform == "darwin":
        pages = mac_statistics(2, 15)  # HOST_VM_INFO, speculative is part of free
        if pages and len(pages) >= 3:
            available = (pages[0] + pages[2]) * os.sysconf("SC_PAGE_SIZE")
            return host_memory(), available
        return None
    values = {}
    for line in read_text(proc / "meminfo").splitlines():
        name, _, raw = line.partition(":")
        if name in ("MemTotal", "MemAvailable"):
            amount, unit = raw.split()
            if unit == "kB":
                values[name] = int(amount) * 1024
    if len(values) == 2:
        return values["MemTotal"], values["MemAvailable"]
    return None


@lru_cache(maxsize=1)
def host_memory():
    if sys.platform == "win32":
        memory = windows_memory()
        return memory[0] if memory else None
    if sys.platform == "darwin":
        try:
            result = subprocess.run(["sysctl", "-n", "hw.memsize"],
                                    text=True, capture_output=True, check=False, timeout=2)
        except (OSError, subprocess.TimeoutExpired):
            return None
        return positive_int(result.stdout)
    try:
        return os.sysconf("SC_PHYS_PAGES") * os.sysconf("SC_PAGE_SIZE")
    except (ValueError, OSError, AttributeError):
        return None


def available_memory(cgroup=CGROUP):
    limits = [host_memory(),
              positive_int(read_text(cgroup / "memory.max")),
              positive_int(read_text(cgroup / "memory/memory.limit_in_bytes"))]
    return min((limit for limit in limits if limit and limit > 0), default=None)


def resource_plan(cpus, memory):
    # Leave 2 GiB for the OS, Dart compiler, JVM and other coordinator processes.
    # These conservative budgets are caps, not predictions of actual usage.
    usable = max(0, memory - 2 * GIB) if memory else None
    tests = min(cpus, max(1, int(usable // (1.5 * GIB)))) if memory else cpus
    builds = min(cpus, max(1, usable // GIB)) if memory else cpus
    return {
        "CI_CPU_COUNT": str(cpus),
        "CI_MEMORY_GIB": f"{memory / GIB:.2f}" if memory else "unknown",
        "CI_TEST_JOBS": str(tests),
        "CI_BUILD_JOBS": str(builds),
        "CMAKE_BUILD_PARALLEL_LEVEL": str(builds),
        "CTEST_PARALLEL_LEVEL": str(tests),
        "CARGO_BUILD_JOBS": str(builds),
        "RUST_TEST_THREADS": str(tests),
    }


def write_environment(path, values):
    # Preserve existing Gradle options, even when they contain newlines. A fresh
    # delimiter avoids turning an option into an unrelated GITHUB_ENV entry.
    with path.open("a", encoding="utf-8") as output:
        for key, value in values.items():
            delimiter = "ci_resources_" + uuid.uuid4().hex
            while delimiter in value.splitlines():
                delimiter = "ci_resources_" + uuid.uuid4().hex
            output.write(f"{key}<<{delimiter}\n{value}\n{delimiter}\n")


def summary(text):
    print(text, flush=True)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a", encoding="utf-8") as output:
            output.write(text + "\n\n")


def configure():
    plan = resource_plan(available_cpus(), available_memory())
    jobs = plan["CI_BUILD_JOBS"]
    plan["GRADLE_OPTS"] = (os.environ.get("GRADLE_OPTS", "")
                           + f" -Dorg.gradle.parallel=true -Dorg.gradle.workers.max={jobs}").strip()
    if os.environ.get("GITHUB_ENV"):
        write_environment(Path(os.environ["GITHUB_ENV"]), plan)
    summary("### Runner 资源预算\n\n"
            "| 可用 CPU | 内存 GiB | 测试并发 | 编译并发 |\n"
            "| ---: | ---: | ---: | ---: |\n"
            f"| {plan['CI_CPU_COUNT']} | {plan['CI_MEMORY_GIB']} | "
            f"{plan['CI_TEST_JOBS']} | {jobs} |\n\n"
            "并发预算以任务可用资源为准。预留 2 GiB，每个测试进程按 1.5 GiB、编译任务按 1 GiB 限制。"
            "文件内串行、编译队列及 I/O 仍可能限制 CPU 利用率。")


SAMPLE_SECONDS = 1.0


def probe(reader):
    # Missing counters must not change the outcome of the wrapped command.
    try:
        return reader()
    except (OSError, AttributeError, ValueError, ctypes.ArgumentError, subprocess.SubprocessError):
        return None


class MachineUsage:
    def __init__(self):
        self.previous = None
        self.busy = self.total = 0
        self.cpu_peak = 0
        self.memory_sum = self.memory_samples = 0
        self.memory_peak = self.capacity = 0

    def sample(self):
        cpu = probe(machine_cpu)
        if cpu is not None:
            if self.previous is not None:
                busy = cpu[0] - self.previous[0]
                total = cpu[1] - self.previous[1]
                # Ignore resets, wraparound and sub-tick windows.
                if total > 0 and 0 <= busy <= total:
                    self.busy += busy
                    self.total += total
                    self.cpu_peak = max(self.cpu_peak, busy / total)
            self.previous = cpu
        memory = probe(machine_memory)
        if memory is not None:
            total, available = memory
            if total and 0 <= available <= total:
                used = total - available
                self.memory_sum += used
                self.memory_samples += 1
                if used >= self.memory_peak:
                    self.memory_peak, self.capacity = used, total

    def observe(self, stop):
        while not stop.wait(SAMPLE_SECONDS):
            self.sample()

    def columns(self):
        cpu = peak = memory = maximum = "—"
        if self.total:
            average = self.busy / self.total
            cpu, peak = f"{average:.1%}", f"{self.cpu_peak:.1%}"
            cores = os.cpu_count()
            if cores:
                cpu += f"（{average * cores:.2f} / {cores} 核）"
        if self.memory_samples:
            memory = f"{self.memory_sum / self.memory_samples / GIB:.2f}"
            maximum = (f"{self.memory_peak / GIB:.2f} / {self.capacity / GIB:.2f}"
                       f"（{self.memory_peak / self.capacity:.1%}）")
        return f"{cpu} | {peak} | {memory} | {maximum}"


def run_measured(label, command):
    usage = MachineUsage()
    stop = threading.Event()
    monitor = threading.Thread(target=usage.observe, args=(stop,), daemon=True)
    usage.sample()
    try:
        monitor.start()
    except RuntimeError:
        # Under resource pressure still run the build and sample both ends.
        monitor = None
    started = time.monotonic()
    try:
        status = subprocess.call(command)
        if status < 0:
            status = 128 - status
    except OSError as error:
        print(f"Cannot start CI command: {error}", file=sys.stderr)
        status = 127
    except KeyboardInterrupt:
        status = 130
    finally:
        elapsed = max(time.monotonic() - started, 0.001)
        stop.set()
        if monitor is not None:
            monitor.join()
        usage.sample()
    label = label.replace("|", "/").replace("\n", " ").replace("\r", " ")
    timing = ("起止各采样一次，期间约每秒采样。" if monitor is not None
              else "仅在命令起止时采样。")
    summary(f"### {label} · Runner 整机资源\n\n"
            "| 退出码 | 耗时（秒） | 整机 CPU 平均 | CPU 采样峰值 | 内存均值（GiB） | 内存峰值 / 总量（GiB） |\n"
            "| ---: | ---: | ---: | ---: | ---: | ---: |\n"
            f"| {status} | {elapsed:.2f} | {usage.columns()} |\n\n"
            "统计命令运行期间整台 Runner 的负载，包含常驻服务和其他任务。"
            f"{timing}CPU 按全机计数器差值计算，内存为物理总量减可用量。"
            "短峰可能漏采，缺少有效数据时显示 —。")
    return status


def main():
    # Actions consumes UTF-8 on all runners, including Windows redirected output.
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="mode", required=True)
    commands.add_parser("configure")
    runner = commands.add_parser("run")
    runner.add_argument("--label", required=True)
    runner.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if args.mode == "configure":
        configure()
        return 0
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    if not command:
        parser.error("run requires a command after --")
    return run_measured(args.label, command)


if __name__ == "__main__":
    sys.exit(main())
