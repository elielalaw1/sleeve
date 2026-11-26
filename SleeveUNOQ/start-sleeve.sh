#!/bin/sh
# Run on UNO Q after App Lab has generated .cache/app-compose.yaml.
set -eu
cd "$(dirname "$0")"
if [ ! -f .cache/app-compose.yaml ]; then
    echo 'Start Sleeve once in App Lab to compile and upload the sketch, then run this script.' >&2
    exit 1
fi
if [ ! -S /run/dbus/system_bus_socket ]; then
    echo 'Host Bluetooth D-Bus socket is unavailable. Check the board Bluetooth service.' >&2
    exit 1
fi
docker compose -f .cache/app-compose.yaml -f bluetooth.compose.yaml up -d
