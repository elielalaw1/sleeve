#!/usr/bin/env python3
"""Finish App Lab's headless startup with Bluetooth mounts and fresh MCU data."""
import base64
import fcntl
import json
import subprocess
import time
from pathlib import Path
from urllib.request import urlopen

APP = Path(__file__).resolve().parent.parent
APP_ID = base64.urlsafe_b64encode(('user:' + APP.name).encode()).decode().rstrip('=')
COMPOSE = ['docker', 'compose', '-f', str(APP / '.cache/app-compose.yaml'),
           '-f', str(APP / 'bluetooth.compose.yaml')]


def log(message):
    print('Sleeve startup: ' + message, flush=True)


def get_json(url):
    try:
        with urlopen(url, timeout=2) as response:
            return json.load(response)
    except (OSError, ValueError):
        return None


def app_state():
    return (get_json('http://127.0.0.1:8800/v1/apps/' + APP_ID) or {}).get('status')


def healthy():
    data = get_json('http://127.0.0.1:7000/health') or {}
    age = data.get('mcuAge')
    return data.get('bleOnline') is True and isinstance(age, (int, float)) and 0 <= age < 3


def run(command, timeout):
    log('Running ' + ('Bluetooth configuration' if command[0] == 'docker' else 'App Lab startup'))
    try:
        return subprocess.run(command, cwd=APP, timeout=timeout, check=False).returncode == 0
    except subprocess.TimeoutExpired:
        log('Command timed out; will retry')
        return False


def wait_for_idle(timeout=100):
    until = time.monotonic() + timeout
    quiet_since = None
    while time.monotonic() < until:
        state = app_state()
        if state is not None and state not in ('starting', 'stopping', 'building', 'initializing'):
            if quiet_since is None:
                quiet_since = time.monotonic()
            if time.monotonic() - quiet_since >= 3:
                return True
        else:
            quiet_since = None
        time.sleep(1)
    return False


def wait_for_health(timeout=15):
    until = time.monotonic() + timeout
    consecutive = 0
    while time.monotonic() < until:
        consecutive = consecutive + 1 if healthy() else 0
        if consecutive >= 3:
            return True
        time.sleep(1)
    return False


def main():
    (APP / '.cache').mkdir(exist_ok=True)
    with (APP / '.cache/sleeve-startup.lock').open('w') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            log('Another startup check is already running')
            return 0
        for attempt in range(3):
            log('Startup check ' + str(attempt + 1))
            if not wait_for_idle():
                log('App Lab is still starting; systemd will retry')
                return 1
            if (APP / '.cache/app-compose.yaml').exists():
                if run(COMPOSE + ['up', '-d'], 45) and wait_for_health():
                    log('READY: MCU data and Bluetooth are online')
                    return 0
            log('MCU is not online; restarting Sleeve through App Lab')
            run(['arduino-app-cli', 'app', 'stop', str(APP)], 30)
            if not run(['arduino-app-cli', 'app', 'start', str(APP), '--no-prepare'], 120):
                log('App Lab start failed; retrying after the GPIO interface settles')
                time.sleep(5)
                continue
            if run(COMPOSE + ['up', '-d'], 45) and wait_for_health(20):
                log('READY: MCU data and Bluetooth are online')
                return 0
        log('Startup incomplete; systemd will retry automatically')
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
