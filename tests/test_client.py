import pytest

from opendrop.client import AirDropBrowser
from opendrop.config import AirDropConfig


def get_loopback():
    import ifaddr

    for adapter in ifaddr.get_adapters():
        if adapter.name.startswith("lo"):
            return adapter.name
    return None


def _has_ipv6():
    import socket

    try:
        socket.socket(socket.AF_INET6).close()
        return True
    except OSError:
        return False


@pytest.mark.skipif(not _has_ipv6(), reason="IPv6 not available")
def test_browser_setup():
    loopback = get_loopback()
    assert loopback is not None, "Could not find loopback interface"
    config = AirDropConfig(interface=loopback)
    browser = AirDropBrowser(config)
    browser.start()
    browser.stop()
