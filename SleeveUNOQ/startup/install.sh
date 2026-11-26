#!/bin/sh
set -eu
cd "$(dirname "$0")"
install -m 644 sleeve-startup.service /etc/systemd/system/sleeve-startup.service
install -m 644 sleeve-runtime.service /etc/systemd/system/sleeve-runtime.service
install -m 644 sleeve-runtime.timer /etc/systemd/system/sleeve-runtime.timer
systemctl daemon-reload
systemctl enable --now sleeve-startup.service
systemctl enable --now sleeve-runtime.timer
systemctl --no-pager status sleeve-startup.service
