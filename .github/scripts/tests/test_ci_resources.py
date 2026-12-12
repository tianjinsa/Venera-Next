"""Exercise resource limits and command reporting without running a build."""

import contextlib
import importlib.util
import io
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "ci_resources.py"
SPEC = importlib.util.spec_from_file_location("ci_resources", SCRIPT)
CI = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CI)
GIB = CI.GIB


class ResourceBudgetTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def write(self, name, value):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(value, encoding="utf-8")

    def cpus(self):
        with patch.object(CI.os, "cpu_count", return_value=8), \
                patch.object(CI.os, "sched_getaffinity", return_value=set(range(6)), create=True):
            return CI.available_cpus(self.root)

    def test_respects_affinity_without_cgroup_quota(self):
        self.assertEqual(self.cpus(), 6)

    def test_unified_cpu_quota_caps_visible_host_cpus(self):
        self.write("cpu.max", "400000 100000")
        self.assertEqual(self.cpus(), 4)

    def test_fractional_quota_can_use_its_remaining_cpu_time(self):
        self.write("cpu.max", "150000 100000")
        self.assertEqual(self.cpus(), 2)

    def test_unlimited_and_malformed_quotas_use_visible_cpus(self):
        for quota in ("max 100000", "bad quota", "400000 0", "", "too many fields here"):
            with self.subTest(quota=quota):
                self.write("cpu.max", quota)
                self.assertEqual(self.cpus(), 6)

    def test_legacy_cpu_quota(self):
        self.write("cpu/cpu.cfs_quota_us", "200000")
        self.write("cpu/cpu.cfs_period_us", "100000")
        self.assertEqual(self.cpus(), 2)

    def test_cpu_probe_fallbacks_keep_at_least_one_worker(self):
        with patch.object(CI.os, "cpu_count", return_value=None), \
                patch.object(CI.os, "sched_getaffinity", side_effect=OSError, create=True):
            self.assertEqual(CI.available_cpus(self.root), 1)

    def test_memory_uses_smaller_container_limit(self):
        self.write("memory.max", str(4 * GIB))
        with patch.object(CI, "host_memory", return_value=64 * GIB):
            self.assertEqual(CI.available_memory(self.root), 4 * GIB)

    def test_legacy_memory_and_unlimited_sentinel_do_not_inflate_host_memory(self):
        self.write("memory.max", "max")
        self.write("memory/memory.limit_in_bytes", str(2 ** 63 - 4096))
        with patch.object(CI, "host_memory", return_value=16 * GIB):
            self.assertEqual(CI.available_memory(self.root), 16 * GIB)
        self.write("memory/memory.limit_in_bytes", str(3 * GIB))
        with patch.object(CI, "host_memory", return_value=None):
            self.assertEqual(CI.available_memory(self.root), 3 * GIB)

    def test_unknown_memory_is_reported_without_inventing_a_limit(self):
        with patch.object(CI, "host_memory", return_value=None):
            self.assertIsNone(CI.available_memory(self.root))
        plan = CI.resource_plan(4, None)
        self.assertEqual(plan["CI_MEMORY_GIB"], "unknown")
        self.assertEqual(plan["CI_TEST_JOBS"], "4")

    def test_standard_public_linux_and_windows_runners_can_use_all_four_cpus(self):
        plan = CI.resource_plan(4, 16 * GIB)
        for name in ("CI_TEST_JOBS", "CI_BUILD_JOBS", "CARGO_BUILD_JOBS",
                     "CMAKE_BUILD_PARALLEL_LEVEL", "CTEST_PARALLEL_LEVEL", "RUST_TEST_THREADS"):
            self.assertEqual(plan[name], "4", name)

    def test_standard_public_mac_runner_can_use_all_three_cpus(self):
        plan = CI.resource_plan(3, 7 * GIB)
        self.assertEqual(plan["CI_TEST_JOBS"], "3")
        self.assertEqual(plan["CI_BUILD_JOBS"], "3")

    def test_small_memory_caps_tests_and_builds_separately(self):
        plan = CI.resource_plan(8, 4 * GIB)
        self.assertEqual(plan["CI_TEST_JOBS"], "1")
        self.assertEqual(plan["CI_BUILD_JOBS"], "2")
        plan = CI.resource_plan(4, GIB)
        self.assertEqual(plan["CI_TEST_JOBS"], "1")
        self.assertEqual(plan["CI_BUILD_JOBS"], "1")

    def test_configure_preserves_existing_gradle_options_in_github_env(self):
        target = self.root / "env"
        options = "-Dcustom.option=hello\nSECOND_LINE=value"
        with patch.dict(os.environ, {"GITHUB_ENV": str(target), "GRADLE_OPTS": options,
                                    "GITHUB_STEP_SUMMARY": ""}), \
                patch.object(CI, "available_cpus", return_value=4), \
                patch.object(CI, "available_memory", return_value=16 * GIB), \
                contextlib.redirect_stdout(io.StringIO()):
            CI.configure()
        # Decode the actual Actions multiline format, rather than relying on
        # implementation-specific delimiters or exposing Gradle options in logs.
        lines = iter(target.read_text().splitlines())
        values = {}
        for header in lines:
            key, delimiter = header.split("<<")
            body = []
            for line in lines:
                if line == delimiter:
                    break
                body.append(line)
            values[key] = "\n".join(body)
        self.assertEqual(values["CI_TEST_JOBS"], "4")
        self.assertEqual(values["GRADLE_OPTS"], options
                         + " -Dorg.gradle.parallel=true -Dorg.gradle.workers.max=4")
        self.assertNotIn("SECOND_LINE", values)


class MachineUsageTests(unittest.TestCase):
    def test_linux_counts_all_cpus_without_double_counting_guest_or_using_free(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(CI.sys, "platform", "linux"):
            proc = Path(directory)
            (proc / "stat").write_text("cpu 40 2 12 70 4 1 2 1 9 1\ncpu0 2 0 0 0 0\n")
            (proc / "meminfo").write_text(
                "MemTotal: 16777216 kB\nMemFree: 1024 kB\nMemAvailable: 4194304 kB\n")
            self.assertEqual(CI.machine_cpu(proc), (58, 132))
            self.assertEqual(CI.machine_memory(proc), (16 * GIB, 4 * GIB))
            (proc / "meminfo").write_text("MemFree: 1024 kB\n")
            self.assertIsNone(CI.machine_memory(proc))

    def test_windows_kernel_includes_idle_and_physical_memory_includes_services(self):
        def system_times(idle, kernel, user):
            idle._obj.value = 90
            kernel._obj.value = 140
            user._obj.value = 60
            return 1

        def memory(status):
            self.assertEqual(status._obj.length, 64)
            status._obj.total_physical = 16 * GIB
            status._obj.available_physical = 6 * GIB
            return 1

        with patch.object(CI.sys, "platform", "win32"), \
                patch.object(CI.ctypes, "windll", create=True) as windows:
            kernel = windows.kernel32
            kernel.GetActiveProcessorGroupCount.return_value = 1
            kernel.GetSystemTimes.side_effect = system_times
            kernel.GlobalMemoryStatusEx.side_effect = memory
            self.assertEqual(CI.machine_cpu(), (110, 200))
            self.assertEqual(CI.machine_memory(), (16 * GIB, 6 * GIB))
            kernel.GetActiveProcessorGroupCount.return_value = 2
            self.assertIsNone(CI.machine_cpu())

    def test_mac_counts_all_ticks_and_handles_apple_silicon_page_size(self):
        def statistics(port, flavor, values, count):
            data = [30, 10, 55, 5] if flavor == 3 else [100, 300, 200, 40]
            values[:len(data)] = data
            count._obj.value = len(data)
            return 0

        with patch.object(CI.sys, "platform", "darwin"), \
                patch.object(CI, "mac_host") as host, \
                patch.object(CI, "host_memory", return_value=8 * GIB), \
                patch.object(CI.os, "sysconf", return_value=16384, create=True):
            host.return_value = (host.lib, 12)
            host.lib.host_statistics.side_effect = statistics
            self.assertEqual(CI.machine_cpu(), (45, 100))
            self.assertEqual(CI.machine_memory(), (8 * GIB, 300 * 16384))

    def test_average_weights_cpu_ticks_and_peak_includes_intermediate_samples(self):
        usage = CI.MachineUsage()
        with patch.object(CI, "machine_cpu", side_effect=[(50, 100), (130, 200), (150, 350)]), \
                patch.object(CI, "machine_memory", side_effect=[
                    (16 * GIB, 12 * GIB), (16 * GIB, 4 * GIB), (16 * GIB, 8 * GIB)]), \
                patch.dict(os.environ, {"CI_CPU_COUNT": "2", "CI_MEMORY_GIB": "4"}), \
                patch.object(CI.os, "cpu_count", return_value=8):
            for _ in range(3):
                usage.sample()
            self.assertEqual(usage.columns(),
                             "40.0%（3.20 / 8 核） | 80.0% | 8.00 | 12.00 / 16.00（75.0%）")

    def test_resets_missing_and_zero_tick_windows_do_not_make_false_peaks(self):
        usage = CI.MachineUsage()
        with patch.object(CI, "machine_cpu", side_effect=[
                (50, 100), (50, 100), (0, 0), (4, 2), (5, 6)]), \
                patch.object(CI, "machine_memory", side_effect=OSError("no probe")):
            for _ in range(4):
                usage.sample()
            self.assertEqual(usage.columns(), "— | — | — | —")
            usage.sample()
            self.assertTrue(usage.columns().startswith("25.0%"))
            self.assertTrue(usage.columns().endswith(" | 25.0% | — | —"))

    def test_summary_captures_other_load_while_child_is_idle_and_stops_sampler(self):
        observed = CI.threading.Event()
        main = CI.threading.current_thread()
        samplers = set()

        def memory():
            if CI.threading.current_thread() is main:
                return 8 * GIB, 7 * GIB
            samplers.add(CI.threading.current_thread())
            observed.set()
            return 8 * GIB, GIB

        def idle(command):
            self.assertTrue(observed.wait(3))
            return -15

        with patch.object(CI, "SAMPLE_SECONDS", .01), \
                patch.object(CI, "machine_cpu", return_value=None), \
                patch.object(CI, "machine_memory", side_effect=memory), \
                patch.object(CI.subprocess, "call", side_effect=idle), \
                patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": ""}), \
                contextlib.redirect_stdout(io.StringIO()) as output:
            self.assertEqual(CI.run_measured("构建|手机\nTV", ["build"]), 143)
        self.assertIn("构建/手机 TV", output.getvalue())
        self.assertIn("7.00 / 8.00（87.5%）", output.getvalue())
        self.assertIn("| 143 |", output.getvalue())
        self.assertFalse(any(t.is_alive() for t in samplers))


class MeasurementTests(unittest.TestCase):
    def test_wrapper_reports_and_preserves_child_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            report = Path(directory) / "summary.md"
            result = subprocess.run(
                [sys.executable, str(SCRIPT), "run", "--label", "failed child", "--",
                 sys.executable, "-c", "print('child output'); raise SystemExit(7)"],
                env={**os.environ, "GITHUB_STEP_SUMMARY": str(report), "CI_CPU_COUNT": "4"},
                capture_output=True, encoding="utf-8",
            )
            self.assertEqual(result.returncode, 7)
            self.assertIn("child output", result.stdout)
            text = report.read_text(encoding="utf-8")
            self.assertIn("| 7 |", text)
            self.assertIn("failed child", text)
            self.assertIn("整机 CPU 平均", text)
            self.assertNotIn("RSS", text)

    def test_missing_counters_still_report_exit_code_and_elapsed(self):
        with patch.object(CI, "machine_cpu", side_effect=ValueError("bad ticks")), \
                patch.object(CI, "machine_memory", return_value=None), \
                patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": ""}), \
                contextlib.redirect_stdout(io.StringIO()) as output:
            status = CI.run_measured("portable", [sys.executable, "-c", "pass"])
        self.assertEqual(status, 0)
        self.assertIn("| 0 |", output.getvalue())
        self.assertIn("| — | — | — |", output.getvalue())

    def test_thread_limit_still_runs_command_and_interruption_keeps_exit_code(self):
        with patch.object(CI.threading.Thread, "start", side_effect=RuntimeError), \
                patch.object(CI.subprocess, "call", side_effect=KeyboardInterrupt), \
                patch.object(CI, "machine_cpu", side_effect=[(10, 20), (20, 40)]), \
                patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": ""}), \
                contextlib.redirect_stdout(io.StringIO()) as output:
            self.assertEqual(CI.run_measured("cancelled", ["build"]), 130)
        self.assertIn("仅在命令起止时采样", output.getvalue())
        self.assertIn("50.0%", output.getvalue())

    def test_missing_executable_is_a_failure_with_a_summary(self):
        with patch.object(CI.subprocess, "call", side_effect=FileNotFoundError("missing")), \
                patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": ""}), \
                contextlib.redirect_stdout(io.StringIO()) as output, \
                contextlib.redirect_stderr(io.StringIO()):
            status = CI.run_measured("missing", ["missing"])
        self.assertEqual(status, 127)
        self.assertIn("| 127 |", output.getvalue())


if __name__ == "__main__":
    unittest.main()
