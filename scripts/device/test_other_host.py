"""Tests for the test server's second name (scripts/test-server.py, other_host): mise run test:scripts

Many test pages load "the server's other name" to reach another site from the same server. On the
Apple TV that name has to resolve over the network and lead back again, or the page's load never
leaves the TV, or "leaves" for its own site, and the check proves nothing
(docs/bugs/2026-12-05-test-server-other-name-on-lan.md)."""

import importlib.util
import os
import subprocess
import unittest
from unittest import mock

SERVER = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "test-server.py")
spec = importlib.util.spec_from_file_location("test_server", SERVER)
server = importlib.util.module_from_spec(spec)
spec.loader.exec_module(server)

# Documentation addresses (RFC 5737), not a real network.
MAC_ADDRESS = "192.0.2.10"


class FakeConnection:
    def getsockname(self):
        return (MAC_ADDRESS, 8000)


class FakeHandler:
    def __init__(self, host):
        self.headers = {"Host": host}
        self.connection = FakeConnection()


def scutil_says(name):
    return mock.patch.object(
        server.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, stdout=name + "\n"))


class OtherHostTests(unittest.TestCase):
    def test_the_simulator_names_swap(self):
        self.assertEqual(server.other_host(FakeHandler("127.0.0.1:8000")), "localhost")
        self.assertEqual(server.other_host(FakeHandler("localhost:8000")), "127.0.0.1")

    def test_a_lan_address_gets_the_bonjour_name_not_the_dhcp_one(self):
        # A router's DHCP made gethostname() "example.lan"; "example.lan.local" resolves nowhere,
        # so the TV's load of it never reached the server (2026-12-05).
        with scutil_says("Example-Mac"), mock.patch.object(server.socket, "gethostname", return_value="example.lan"):
            self.assertEqual(server.other_host(FakeHandler(MAC_ADDRESS + ":8000")), "Example-Mac.local")

    def test_the_bonjour_name_leads_back_to_the_lan_address(self):
        # Without it a page on the .local name "left" for its own site, and &start=other checked
        # nothing (test page 12l).
        with scutil_says("Example-Mac"):
            self.assertEqual(server.other_host(FakeHandler("Example-Mac.local:8000")), MAC_ADDRESS)
            # WebKit sends the host lowercased.
            self.assertEqual(server.other_host(FakeHandler("example-mac.local:8000")), MAC_ADDRESS)

    def test_without_scutil_the_host_name_is_used(self):
        with mock.patch.object(server.subprocess, "run", side_effect=OSError), \
                mock.patch.object(server.socket, "gethostname", return_value="example-host"):
            self.assertEqual(server.other_host(FakeHandler(MAC_ADDRESS + ":8000")), "example-host.local")


if __name__ == "__main__":
    unittest.main()
