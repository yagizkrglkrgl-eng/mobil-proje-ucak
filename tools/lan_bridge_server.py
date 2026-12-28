"""
Flutter Web + ESP32-S3 WebSocket LAN Koprusu (Tek Port: 8080)
- Normal HTTP isteklerini Flutter build/web klasorunden sunar.
- WebSocket (Upgrade: websocket) isteklerini dogrudan ESP32-S3'e (192.168.1.103:81) aktarir.
Boylece modemde Wi-Fi Client Isolation olsa bile iPhone 11 -> PC (8080) -> ESP32-S3 (81)
gecikmesiz calisir.
"""

import asyncio
import mimetypes
import os
import socket
import ssl
import sys
from pathlib import Path
from urllib.parse import unquote

WEB_ROOT = Path(r"D:\MOBIL PROJE UCAK\flight_sim_app\build\web").resolve()
TOOLS_DIR = Path(__file__).resolve().parent
CERT_FILE = TOOLS_DIR / "cert.pem"
KEY_FILE = TOOLS_DIR / "key.pem"
ESP32_HOST = sys.argv[1] if len(sys.argv) > 1 else "192.168.1.103"
ESP32_PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 81
LISTEN_PORT = int(sys.argv[3]) if len(sys.argv) > 3 else 8080

mimetypes.add_type("application/wasm", ".wasm")
mimetypes.add_type("application/javascript", ".mjs")


async def pipe_stream(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    try:
        while True:
            data = await reader.read(4096)
            if not data:
                break
            writer.write(data)
            await writer.drain()
    except Exception:
        pass
    finally:
        try:
            writer.close()
        except Exception:
            pass


async def handle_client(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    try:
        header_bytes = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), timeout=10.0)
    except Exception:
        writer.close()
        return

    header_text = header_bytes.decode("latin1", errors="ignore")
    lines = header_text.split("\r\n")
    if not lines:
        writer.close()
        return

    # WebSocket Upgrade istegi mi? -> Dogrudan ESP32-S3'e koprule!
    if "upgrade: websocket" in header_text.lower():
        try:
            esp_reader, esp_writer = await asyncio.wait_for(
                asyncio.open_connection(ESP32_HOST, ESP32_PORT),
                timeout=5.0,
            )
        except Exception:
            writer.write(b"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n")
            await writer.drain()
            writer.close()
            return

        # Nagle gecikmesini kapat -> buton ve sensor paketleri aninda (<5ms) iletilsin!
        for w in (writer, esp_writer):
            sock = w.get_extra_info("socket")
            if sock is not None:
                try:
                    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                except Exception:
                    pass

        esp_writer.write(header_bytes)
        await esp_writer.drain()

        await asyncio.gather(
            pipe_stream(reader, esp_writer),
            pipe_stream(esp_reader, writer),
            return_exceptions=True,
        )
        return

    # Normal HTTP GET -> build/web icinden dosya sun
    parts = lines[0].split(" ")
    if len(parts) < 2:
        writer.close()
        return

    raw_path = unquote(parts[1].split("?", 1)[0])
    if raw_path == "/" or raw_path == "":
        raw_path = "/index.html"

    target = (WEB_ROOT / raw_path.lstrip("/")).resolve()
    if not str(target).startswith(str(WEB_ROOT)) or not target.is_file():
        # SPA fallback
        if not "." in Path(raw_path).name:
            target = WEB_ROOT / "index.html"
        else:
            writer.write(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
            await writer.drain()
            writer.close()
            return

    content_type, _ = mimetypes.guess_type(str(target))
    if not content_type:
        content_type = "application/octet-stream"

    body = target.read_bytes()
    resp_headers = (
        "HTTP/1.1 200 OK\r\n"
        f"Content-Type: {content_type}\r\n"
        f"Content-Length: {len(body)}\r\n"
        "Cache-Control: no-cache\r\n"
        "Connection: close\r\n\r\n"
    ).encode("ascii")
    writer.write(resp_headers + body)
    await writer.drain()
    writer.close()


async def main() -> None:
    ssl_ctx = None
    scheme = "http"
    ws_scheme = "ws"
    if CERT_FILE.is_file() and KEY_FILE.is_file():
        ssl_ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ssl_ctx.load_cert_chain(certfile=str(CERT_FILE), keyfile=str(KEY_FILE))
        scheme = "https"
        ws_scheme = "wss"

    server = await asyncio.start_server(handle_client, "0.0.0.0", LISTEN_PORT, ssl=ssl_ctx)
    print(
        f"LAN Kopru Sunucusu aktif: {scheme}://0.0.0.0:{LISTEN_PORT} "
        f"({ws_scheme}://192.168.1.100:{LISTEN_PORT} -> ws://{ESP32_HOST}:{ESP32_PORT})",
        flush=True,
    )
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    os.chdir(str(WEB_ROOT))
    asyncio.run(main())
