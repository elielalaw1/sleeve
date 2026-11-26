"""Demo rescue relay. Install bleak, then run python3 rescue_receiver.py."""
import asyncio
from bleak import BleakClient, BleakScanner
from bleak.exc import BleakError

SERVICE = "e78cbc10-c911-4d6c-828d-b22aeec3e701"
MESSAGE = "e78cbc11-c911-4d6c-828d-b22aeec3e701"
RECEIPT = "e78cbc12-c911-4d6c-828d-b22aeec3e701"


async def receive():
    print("Listening for Sleeve SOS…", flush=True)
    while True:
        try:
            device = await BleakScanner.find_device_by_filter(
                lambda _, ad: SERVICE in ad.service_uuids, service_uuids=[SERVICE])
            if not device:
                continue
            async with BleakClient(device) as client:
                payload = bytes(await client.read_gatt_char(MESSAGE))
                session, separator, message = payload.partition(b"\n")
                if not separator or len(session) != 16 or not message:
                    continue
                print("Distress message:", message.decode(), flush=True)
                await client.write_gatt_char(RECEIPT, session, response=True)
                print("Pickup acknowledged.")
                return
        except (BleakError, TimeoutError, OSError) as error:
            print("Receiver unavailable; retrying:", error, flush=True)
            await asyncio.sleep(2)


if __name__ == "__main__":
    asyncio.run(receive())
