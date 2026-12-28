"""
ESP32-S3 + ADXL345 Mock WebSocket Sunucusu (Harici paket gerektirmez - Saf Python 3)
Devre bagli degilken Flutter uygulamasinin gercek WebSocket haberlesmesini
Windows bilgisayarinizda test etmeniz icin hazirlanmistir.

Kullanim:
    python mock_esp32_server.py

Flutter uygulamasinda baglanti adresini:
    ws://127.0.0.1:81
olarak girip baglanabilirsiniz.

Klavye Kontrolleri (terminal penceresi aktifken):
    W / S  : Pitch (Burun asagi / yukari)
    A / D  : Roll (Sola / saga yatis)
    SPACE  : Gaz butonu (ac/kapa)
    C      : Acilari sifirla (duz ucus)
    M      : Otomatik dalga modu (ac/kapa - eller serbest demo)
    Q      : Cikis
"""

import asyncio
import base64
import hashlib
import json
import math
import struct
import sys
import time

try:
    import msvcrt  # Windows konsol tus okuma
except ImportError:
    msvcrt = None

WS_MAGIC = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
HOST = "0.0.0.0"
PORT = 81


class MockSensorState:
    def __init__(self) -> None:
        self.pitch = 0.0
        self.roll = 0.0
        self.gas = 1
        self.fire = 0
        self.auto_demo = True
        self.running = True
        self.start_time = time.monotonic()

    def step(self) -> dict:
        if self.auto_demo:
            t = time.monotonic() - self.start_time
            self.pitch = 6.0 * math.sin(t * 0.7)
            self.roll = 18.0 * math.sin(t * 0.45)
        else:
            # Yavasca duz ucuga toparlanma
            self.pitch *= 0.96
            self.roll *= 0.96

        p_rad = math.radians(self.pitch)
        r_rad = math.radians(self.roll)
        ax = -math.sin(p_rad)
        ay = math.sin(r_rad) * math.cos(p_rad)
        az = math.cos(r_rad) * math.cos(p_rad)
        return {
            "p": round(self.pitch, 2),
            "r": round(self.roll, 2),
            "g": self.gas,
            "f": self.fire,
            "ax": round(ax, 2),
            "ay": round(ay, 2),
            "az": round(az, 2),
            "ok": 1,
        }


state = MockSensorState()
clients: set[asyncio.StreamWriter] = set()


def encode_ws_text(message: str) -> bytes:
    payload = message.encode("utf-8")
    n = len(payload)
    if n < 126:
        return bytes([0x81, n]) + payload
    if n < 65536:
        return struct.pack("!BBH", 0x81, 126, n) + payload
    return struct.pack("!BBQ", 0x81, 127, n) + payload


async def send_text(writer: asyncio.StreamWriter, text: str) -> None:
    writer.write(encode_ws_text(text))
    await writer.drain()


async def read_ws_frame(reader: asyncio.StreamReader) -> tuple[int, bytes] | None:
    try:
        header = await reader.readexactly(2)
    except (asyncio.IncompleteReadError, ConnectionError):
        return None

    b0, b1 = header[0], header[1]
    opcode = b0 & 0x0F
    masked = (b1 & 0x80) != 0
    length = b1 & 0x7F

    if length == 126:
        ext = await reader.readexactly(2)
        length = struct.unpack("!H", ext)[0]
    elif length == 127:
        ext = await reader.readexactly(8)
        length = struct.unpack("!Q", ext)[0]

    mask_key = await reader.readexactly(4) if masked else b""
    data = await reader.readexactly(length) if length > 0 else b""

    if masked and mask_key:
        data = bytes(b ^ mask_key[i % 4] for i, b in enumerate(data))
    return opcode, data


async def handle_client(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    peer = writer.get_extra_info("peername")
    try:
        raw_req = await reader.readuntil(b"\r\n\r\n")
    except Exception:
        writer.close()
        return

    req_text = raw_req.decode("utf-8", errors="ignore")
    ws_key = None
    for line in req_text.split("\r\n"):
        if line.lower().startswith("sec-websocket-key:"):
            ws_key = line.split(":", 1)[1].strip()
            break

    if not ws_key:
        writer.write(b"HTTP/1.1 400 Bad Request\r\n\r\n")
        await writer.drain()
        writer.close()
        return

    accept_val = base64.b64encode(
        hashlib.sha1((ws_key + WS_MAGIC).encode("utf-8")).digest()
    ).decode("ascii")
    response = (
        "HTTP/1.1 101 Switching Protocols\r\n"
        "Upgrade: websocket\r\n"
        "Connection: Upgrade\r\n"
        f"Sec-WebSocket-Accept: {accept_val}\r\n\r\n"
    )
    writer.write(response.encode("ascii"))
    await writer.drain()

    clients.add(writer)
    print(f"\n[WS] Istemci baglandi: {peer}")
    await send_text(writer, json.dumps({"event": "connected", "device": "MOCK-ESP32-S3"}))

    try:
        while True:
            frame = await read_ws_frame(reader)
            if frame is None:
                break
            opcode, payload = frame
            if opcode == 0x8:  # Close
                break
            if opcode == 0x9:  # Ping -> Pong
                writer.write(bytes([0x8A, len(payload)]) + payload)
                await writer.drain()
            elif opcode == 0x1:  # Text
                msg = payload.decode("utf-8", errors="ignore")
                if "crash" in msg:
                    print("\n[GERI BILDIRIM] Flutter'dan KAZA komutu geldi -> ESP32 LED KIRMIZI!")
                elif "cal" in msg:
                    state.pitch = 0.0
                    state.roll = 0.0
                    print("\n[GERI BILDIRIM] Kalibrasyon sifirlandi.")
                    await send_text(writer, json.dumps({"event": "calibrated"}))
                elif "ping" in msg:
                    await send_text(writer, json.dumps({"pong": 1}))
    except Exception:
        pass
    finally:
        clients.discard(writer)
        print(f"\n[WS] Istemci ayrildi: {peer}")
        try:
            writer.close()
            await writer.wait_closed()
        except Exception:
            pass


async def broadcast_loop() -> None:
    while state.running:
        if clients:
            payload = json.dumps(state.step())
            dead = []
            for w in list(clients):
                try:
                    await send_text(w, payload)
                except Exception:
                    dead.append(w)
            for w in dead:
                clients.discard(w)
        await asyncio.sleep(0.025)  # 40 Hz


async def keyboard_loop() -> None:
    while state.running:
        if msvcrt is not None and msvcrt.kbhit():
            ch = msvcrt.getch()
            try:
                key = ch.decode("utf-8").lower()
            except Exception:
                key = ""

            if key == "q":
                state.running = False
                break
            elif key == "m":
                state.auto_demo = not state.auto_demo
                print(f"\n[MOD] Otomatik demo: {'ACIK' if state.auto_demo else 'MANUEL (WASD + SPACE)'}")
            elif key == " ":
                state.gas = 0 if state.gas else 1
                print(f"\n[GAZ] {'ACIK (1)' if state.gas else 'KAPALI (0)'}")
            elif key == "f":
                state.fire = 0 if state.fire else 1
                print(f"\n[ATES] {'ACIK (1)' if state.fire else 'KAPALI (0)'}")
            elif key == "c":
                state.pitch = 0.0
                state.roll = 0.0
            elif key in ("w", "s", "a", "d"):
                state.auto_demo = False
                if key == "w":
                    state.pitch = max(-45.0, state.pitch - 6.0)
                elif key == "s":
                    state.pitch = min(45.0, state.pitch + 6.0)
                elif key == "a":
                    state.roll = max(-55.0, state.roll - 8.0)
                elif key == "d":
                    state.roll = min(55.0, state.roll + 8.0)
        await asyncio.sleep(0.03)


async def status_loop() -> None:
    while state.running:
        mode = "AUTO" if state.auto_demo else "MANUEL"
        sys.stdout.write(
            f"\r[{mode}] Istemci:{len(clients)} | Pitch:{state.pitch:6.1f} | "
            f"Roll:{state.roll:6.1f} | Gaz:{state.gas}   "
        )
        sys.stdout.flush()
        await asyncio.sleep(0.25)


async def main() -> None:
    server = await asyncio.start_server(handle_client, HOST, PORT)
    print("============================================================")
    print("  ESP32-S3 Mock WebSocket Sunucusu Baslatildi!")
    print(f"  Adres: ws://127.0.0.1:{PORT}")
    print("  Kontroller: M (Oto/Manuel), W/A/S/D, SPACE (Gaz), C (Sifirla), Q (Cikis)")
    print("============================================================")

    async with server:
        tasks = [
            asyncio.create_task(broadcast_loop()),
            asyncio.create_task(keyboard_loop()),
            asyncio.create_task(status_loop()),
        ]
        while state.running:
            await asyncio.sleep(0.1)
        for t in tasks:
            t.cancel()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print("\nKapatildi.")
