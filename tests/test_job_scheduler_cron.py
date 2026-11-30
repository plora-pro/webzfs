import shlex

import pytest

from services import job_scheduler


@pytest.fixture
def cron_env(tmp_path, monkeypatch):
    generated = tmp_path / "generated"
    generated.mkdir()
    monkeypatch.setattr(job_scheduler, "_generated_unit_dir", lambda: generated)
    monkeypatch.setattr(job_scheduler, "_is_linux", lambda: True)
    monkeypatch.setattr(job_scheduler, "_app_directory", lambda: "/opt/webzfs")
    monkeypatch.setenv(job_scheduler.SCHEDULER_ENV, "cron")
    monkeypatch.setenv("PATH", "/opt/webzfs/.venv/bin:/usr/sbin:/usr/bin")

    crontab = {"text": "MAILTO=\"\"\n15 4 * * * /usr/local/bin/backup\n"}
    tasks = []
    monkeypatch.setattr(job_scheduler, "collect_scheduled_tasks", lambda: tasks)

    def systemctl(*args, check=True):
        raise AssertionError(f"systemctl called in cron mode: {args}")

    scheduler = job_scheduler.TaskScheduler()
    monkeypatch.setattr(scheduler, "_read_crontab", lambda: crontab["text"])
    monkeypatch.setattr(scheduler, "_write_crontab", lambda text: crontab.update(text=text))
    monkeypatch.setattr(scheduler, "_systemctl", systemctl)
    return scheduler, crontab, tasks


def managed_lines(text):
    lines = text.splitlines()
    begin = lines.index(job_scheduler.CRON_MARKER_BEGIN)
    end = lines.index(job_scheduler.CRON_MARKER_END)
    return lines[begin + 1:end]


@pytest.mark.parametrize("value, expected", [("cron", False), ("CRON", False), ("", True), ("systemd", True)])
def test_scheduler_env_selects_backend(monkeypatch, value, expected):
    monkeypatch.setattr(job_scheduler, "_is_linux", lambda: True)
    monkeypatch.setenv(job_scheduler.SCHEDULER_ENV, value)
    assert job_scheduler._uses_systemd() is expected


def test_non_linux_never_uses_systemd(monkeypatch):
    monkeypatch.setattr(job_scheduler, "_is_linux", lambda: False)
    monkeypatch.delenv(job_scheduler.SCHEDULER_ENV, raising=False)
    assert job_scheduler._uses_systemd() is False


def test_register_writes_cron_line_with_path_and_home(cron_env):
    scheduler, crontab, tasks = cron_env
    tasks.append({"task_type": "smart", "task_id": "abc-1", "schedule": "0 2 * * 0", "enabled": True})
    scheduler.register_task("smart", "abc-1", "0 2 * * 0")

    [line] = managed_lines(crontab["text"])
    assert line.startswith("0 2 * * 0 cd /opt/webzfs && HOME=/opt/webzfs ")
    assert "PATH=" + shlex.quote("/opt/webzfs/.venv/bin:/usr/sbin:/usr/bin") + " " in line
    assert "-m services.task_runner --task-type smart --task-id abc-1" in line
    assert line.endswith(">> /opt/webzfs/webzfs_tasks.log 2>&1")


def test_foreign_crontab_lines_are_kept(cron_env):
    scheduler, crontab, tasks = cron_env
    tasks.append({"task_type": "scrub", "task_id": 1, "schedule": "0 1 * * *", "enabled": True})
    scheduler.sync_all()
    scheduler.sync_all()
    text = crontab["text"]
    assert text.startswith("MAILTO=\"\"\n15 4 * * * /usr/local/bin/backup\n")
    assert text.count(job_scheduler.CRON_MARKER_BEGIN) == 1
    assert len(managed_lines(text)) == 1


def test_disabled_and_removed_tasks_leave_the_block(cron_env):
    scheduler, crontab, tasks = cron_env
    tasks.extend([
        {"task_type": "smart", "task_id": "a", "schedule": "0 2 * * 0", "enabled": True},
        {"task_type": "smart", "task_id": "b", "schedule": "0 3 22 * *", "enabled": False},
        {"task_type": "health", "task_id": 3, "schedule": "not a cron", "enabled": True},
    ])
    scheduler.sync_all()
    [line] = managed_lines(crontab["text"])
    assert line.startswith("0 2 * * 0 ") and "--task-id a " in line

    tasks.clear()
    scheduler.unregister_task("smart", "a")
    assert managed_lines(crontab["text"]) == []


def test_status_reports_cron(cron_env):
    scheduler, crontab, tasks = cron_env
    assert scheduler.get_scheduler_status("smart", "a")["backend"] == "cron"
    assert scheduler.get_registration_error("smart", "a") == ""
