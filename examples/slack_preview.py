# /// script
# requires-python = ">=3.11"
# dependencies = ["bleak>=1,<4", "pillow>=10"]
# ///
"""Run `uv run examples/slack_preview.py --custom` for a mock Slack card on macOS."""

import argparse
import asyncio
import io
import struct

from bleak import BleakClient, BleakScanner
from PIL import Image, ImageDraw, ImageFont

WRITE = "49535343-8841-43f4-a8d4-ecbe34729bb3"
NOTIFY = ("49535343-1e4d-4bd9-ba61-23c647249616", "49535343-aca3-481c-91ec-d85e28a60318")


def slack_card():
    card = Image.new("RGB", (160, 128), "#170f20")
    # Four rotations of the Slack mark: https://commons.wikimedia.org/wiki/File:Slack_icon_2019.svg
    logo = Image.new("RGB", (152, 152), "#170f20")
    for color in ("#36C5F0", "#2EB67D", "#ECB22E", "#E01E5A"):
        draw = ImageDraw.Draw(logo)
        draw.rounded_rectangle((0, 40, 71, 71), 16, fill=color)
        draw.ellipse((40, 0, 71, 31), fill=color)
        draw.rectangle((56, 16, 71, 31), fill=color)
        logo = logo.transpose(Image.Transpose.ROTATE_90)
    card.paste(logo.resize((38, 38), Image.Resampling.LANCZOS), (61, 11))
    draw = ImageDraw.Draw(card)
    font = "/System/Library/Fonts/Helvetica.ttc"
    draw.text((80, 69), "John Wong", font=ImageFont.truetype(font, 21, index=1), anchor="mm", fill="white")
    draw.text((80, 100), "Hey, got a min?", font=ImageFont.truetype(font, 18), anchor="mm", fill="#e6d9f1")
    buf = io.BytesIO()
    card.save(buf, "JPEG", quality=90, subsampling=0)
    return buf.getvalue()


# BLE envelope and JPEG format: https://github.com/neon9809/hermes-minitoo/blob/main/scripts/minitoo.py
def commands(custom):
    if not custom:
        message = b"Slack: Test message"
        yield bytes([0x50, 0x0D, len(message)]) + message
        return
    jpeg = slack_card()
    blob = struct.pack(">BBHBBBI", 0x23, 1, 150, 8, 10, 1, len(jpeg)) + jpeg
    yield struct.pack("<BBI", 0x8B, 0, len(blob))
    for index, offset in enumerate(range(0, len(blob), 256)):
        yield struct.pack("<BBIH", 0x8B, 1, len(blob), index) + blob[offset:offset + 256]


def envelope(number, payload):
    body = struct.pack("<HBI", len(payload) + 7, 1, number) + payload
    return b"\xfe\xef\xaa\x55" + body + struct.pack("<H", sum(body) & 0xFFFF)


async def main(custom):
    packets = list(commands(custom))
    devices = await BleakScanner.discover(timeout=4, return_adv=True)
    matches = [d for d, ad in devices.values() if "Divoom MiniToo-App" in (ad.local_name, d.name)]
    if len(matches) != 1:
        raise SystemExit(f"Found {len(matches)} MiniToo-App devices. No alert sent.")

    async with BleakClient(matches[0], timeout=12) as client:
        ack = asyncio.Event()
        expected = None

        def received(_, data):
            if expected and expected in data:
                ack.set()

        channels = [uuid for uuid in NOTIFY if client.services.get_characteristic(uuid)]
        writer = client.services.get_characteristic(WRITE)
        if not channels or not writer:
            raise SystemExit("MiniToo Bluetooth service not available. No alert sent.")
        for uuid in channels:
            await client.start_notify(uuid, received)
        size = writer.max_write_without_response_size
        for number, payload in enumerate(packets, 1):
            ack.clear()
            expected = b"\x04\x33\x55" + struct.pack("<I", number)
            wire = envelope(number, payload)
            for i in range(0, len(wire), size):
                if i:
                    await asyncio.sleep(0.01)
                await client.write_gatt_char(WRITE, wire[i:i + size], response=False)
            try:
                await asyncio.wait_for(ack.wait(), timeout=3)
            except TimeoutError:
                raise SystemExit(f"No confirmation for packet {number} of {len(packets)}.")
            await asyncio.sleep(0.02)
        print(f"MiniToo acknowledged all {len(packets)} packets.", flush=True)
        if custom:
            print("The card stays on screen after disconnect. Select the clock on the MiniToo to dismiss it.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Preview a sample notification without accessing Slack.")
    parser.add_argument("--custom", action="store_true", help="Show a persistent Slack card instead of a temporary icon.")
    asyncio.run(main(parser.parse_args().custom))
