#!/usr/bin/env python3
"""Recover a persistent MCU-stream failure, without interrupting normal App Lab uploads."""
import base64
import json
from pathlib import Path
import subprocess
import time
from urllib.request import urlopen

APP = Path(__file__).resolve().parent.parent
STATE = APP / '.cache/runtime-health.json'
APP_ID = base64.urlsafe_b64encode(('user:' + APP.name).encode()).decode().rstrip('=')


def get(url):
    try:
        with urlopen(url, timeout=2) as response:
            return json.load(response)
    except (OSError, ValueError):
        return None


def should_recover(health, state, now, boot):
    if state.get('boot') != boot:
        state = {'boot': boot}
    age = (health or {}).get('mcuAge')
    fresh = isinstance(age, (int, float)) and 0 <= age < 5
    if fresh:
        state.pop('staleSince', None)
        return False, state
    state.setdefault('staleSince', now)
    stale = now - state['staleSince'] >= 15
    cooldown = now - state.get('lastRecovery', -10000) >= 120
    return stale and cooldown, state


def main():
    active = subprocess.run(['systemctl', 'is-active', 'sleeve-startup.service'], capture_output=True, text=True)
    if active.stdout.strip() == 'activating':
        return 0
    app = get('http://127.0.0.1:8800/v1/apps/' + APP_ID) or {}
    if app.get('status') != 'running':
        return 0
    try:
        state = json.loads(STATE.read_text())
    except (OSError, ValueError):
        state = {}
    now = time.monotonic()
    boot = Path('/proc/sys/kernel/random/boot_id').read_text().strip()
    recover, state = should_recover(get('http://127.0.0.1:7000/health'), state, now, boot)
    if recover:
        state['lastRecovery'] = now
        state['recoveries'] = state.get('recoveries', 0) + 1
    STATE.parent.mkdir(exist_ok=True)
    temporary = STATE.with_suffix('.tmp')
    temporary.write_text(json.dumps(state))
    temporary.replace(STATE)
    if recover:
        print('Persistent MCU stream failure; requesting Sleeve recovery.', flush=True)
        return subprocess.run(['/usr/bin/python3', str(APP / 'startup/ensure-sleeve.py')], check=False).returncode
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
