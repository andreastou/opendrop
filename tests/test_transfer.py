import threading
from http.server import ThreadingHTTPServer

from PIL import Image

from opendrop.client import AirDropClient
from opendrop.config import AirDropConfig
from opendrop.server import AirDropServerHandler


def _start_server(config):
    """Run the AirDrop HTTPS handler on IPv4 loopback (no AWDL/mDNS needed)."""
    handler = type("Handler", (AirDropServerHandler,), {"config": config})
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    httpd.socket = config.get_ssl_context().wrap_socket(httpd.socket, server_side=True)
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    return httpd


def test_discover_ask_upload(tmp_path):
    receive_dir = tmp_path / "inbox"
    server_config = AirDropConfig(
        airdrop_dir=str(tmp_path / "server"),
        computer_name="Bazzite PC",
        interface="lo",
        receive_dir=str(receive_dir),
    )
    client_config = AirDropConfig(airdrop_dir=str(tmp_path / "client"), interface="lo")
    httpd = _start_server(server_config)
    try:
        photo = tmp_path / "photo.jpg"
        Image.new("RGB", (800, 600), (200, 30, 30)).save(photo)

        client = AirDropClient(client_config, ("127.0.0.1", httpd.server_port))
        assert client.send_discover() == "Bazzite PC"
        assert client.send_ask(str(photo))
        assert client.send_upload(str(photo))

        received = receive_dir / "photo.jpg"
        assert received.read_bytes() == photo.read_bytes()
    finally:
        httpd.shutdown()
        httpd.server_close()
