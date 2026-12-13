"""Check RTC update behavior without writing any hardware or system settings."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class SyncRtcTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="pcf8523-sync-test-")
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.device = self.root / "7-0068"
        (self.device / "rtc" / "rtc7").mkdir(parents=True)
        self.driver = self.root / "rtc-pcf8523"
        self.driver.mkdir()
        (self.device / "driver").symlink_to(self.driver)
        self.log = self.root / "calls"
        self.log.write_text("")

        # Only relocate sysfs for the fixture; run the production shell logic.
        source = (Path(__file__).resolve().parents[1] / "sync-rtc.sh").read_text()
        original = "device=/sys/bus/i2c/devices/7-0068"
        self.assertEqual(source.count(original), 1)
        self.script = self.root / "sync-rtc.sh"
        self.script.write_text(source.replace(original, f"device={self.device}"))

        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.mock("timedatectl", '''
if [[ "$TEST_SYNC" == unavailable ]]; then exit 1; fi
printf '%s\\n' "$TEST_SYNC"
''')
        self.mock("hwclock", '''
printf '%s\\n' "$*" >> "$TEST_LOG"
case " $* " in
    *' --systohc '*) exit "$TEST_WRITE_STATUS" ;;
    *' --show '*) exit "$TEST_READ_STATUS" ;;
    *) exit 99 ;;
esac
''')

    def mock(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/bash\nset -eu\n" + body)
        path.chmod(0o755)

    def run_sync(self, sync="yes", write_status="0", read_status="0"):
        env = dict(os.environ, PATH=f"{self.bin}:" + os.environ["PATH"],
                   TEST_LOG=str(self.log), TEST_SYNC=sync,
                   TEST_WRITE_STATUS=write_status, TEST_READ_STATUS=read_status)
        result = subprocess.run(["bash", str(self.script)], env=env,
                                text=True, capture_output=True)
        return result, self.log.read_text().splitlines()

    def test_synchronized_time_is_written_to_discovered_rtc_in_utc(self):
        result, calls = self.run_sync()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(calls, [
            "--rtc=/dev/rtc7 --systohc --utc --noadjfile",
            "--rtc=/dev/rtc7 --show --utc --noadjfile",
        ])
        self.assertIn("updated from synchronized system time", result.stdout)

    def test_unsynchronized_or_unknown_status_never_accesses_rtc(self):
        for status in ("no", "", "unavailable", "unexpected"):
            with self.subTest(status=status):
                result, calls = self.run_sync(sync=status)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(calls, [])
                self.assertIn("Skipping PCF8523 update", result.stdout)

    def test_wrong_driver_never_accesses_rtc(self):
        (self.device / "driver").unlink()
        wrong_driver = self.root / "different-driver"
        wrong_driver.mkdir()
        (self.device / "driver").symlink_to(wrong_driver)
        result, calls = self.run_sync()
        self.assertEqual(result.returncode, 1)
        self.assertEqual(calls, [])

    def test_missing_driver_never_accesses_rtc(self):
        (self.device / "driver").unlink()
        result, calls = self.run_sync()
        self.assertEqual(result.returncode, 1)
        self.assertEqual(calls, [])

    def test_missing_rtc_never_calls_hwclock(self):
        (self.device / "rtc" / "rtc7").rmdir()
        result, calls = self.run_sync()
        self.assertEqual(result.returncode, 1)
        self.assertEqual(calls, [])

    def test_write_failure_is_reported_without_reading_back(self):
        result, calls = self.run_sync(write_status="1")
        self.assertEqual(result.returncode, 1)
        self.assertEqual(len(calls), 1)
        self.assertIn("Failed to update", result.stderr)

    def test_readback_failure_is_reported(self):
        result, calls = self.run_sync(read_status="1")
        self.assertEqual(result.returncode, 1)
        self.assertEqual(len(calls), 2)
        self.assertIn("read-back failed", result.stderr)
        self.assertNotIn("updated from synchronized system time", result.stdout)


if __name__ == "__main__":
    unittest.main()
