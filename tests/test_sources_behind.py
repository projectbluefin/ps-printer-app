import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import Mock, patch

from scripts import sources_behind as check


class SourcesBehindTest(unittest.TestCase):
    def test_compare_supported_pin_formats(self):
        pins = {
            "hplip-hpps": "url: sourceforge:hplip/hplip-3.26.10.tar.gz",
            "hplip-ps": "ref: debian/3.26.4+dfsg0-3-0-gf27f786",
            "pyppd": "ref: release-1-1-0-0-g29ccf6",
            "buildstream-plugins-community": (
                "url: pypi:source/b/buildstream-plugins-community/"
                "buildstream_plugins_community-2.3.1.tar.gz"
            ),
        }
        fedora = Mock(side_effect={"hplip": "3.26.10", "pyppd": "1.0.0",
                                  "python-buildstream-plugins-community": None}.get)
        upstream = Mock(side_effect=lambda package: ("1.2.0", "OpenPrinting")
                        if package == "pyppd" else (None, "PyPI"))
        with TemporaryDirectory() as directory:
            elements = Path(directory)
            for name, (folder, _, _) in check.SOURCES.items():
                target = elements / folder / f"{name}.bst"
                target.parent.mkdir(exist_ok=True)
                target.write_text(f"sources:\n  - {pins[name]}\n")
            results = check.compare(elements, fedora, upstream)
        self.assertEqual(results["hplip-hpps"][:2], ("current", "3.26.10"))
        self.assertEqual(results["hplip-ps"], ("behind", "3.26.4", "3.26.10", "Fedora 44"))
        self.assertEqual(results["pyppd"], ("behind", "1.1.0", "1.2.0", "OpenPrinting"))
        self.assertEqual(results["buildstream-plugins-community"][0], "uncovered")
        self.assertIn("Not covered", check.render(results, ["hplip-ps"], "example run"))
        self.assertEqual(fedora.call_count, 2)

    def test_unrecognized_pin(self):
        with TemporaryDirectory() as directory:
            elements = Path(directory)
            for name, (folder, _, _) in check.SOURCES.items():
                target = elements / folder / f"{name}.bst"
                target.parent.mkdir(exist_ok=True)
                target.write_text("ref: some-snapshot\n")
            lookup = Mock()
            results = check.compare(elements, lookup)
        lookup.assert_not_called()
        self.assertTrue(all(result[0] == "uncovered" for result in results.values()))

    def test_tracking_issue_actions(self):
        results = {"hplip-ps": ("behind",)}
        self.assertEqual(check.decide(results, None), ("open", ["hplip-ps"]))
        self.assertEqual(check.decide(results, ["hplip-ps"]), ("update", ["hplip-ps"]))
        self.assertEqual(check.decide(results, ["pyppd"]), ("comment", ["hplip-ps"]))
        results["pyppd"] = ("failed",)
        self.assertEqual(check.decide(results, ["pyppd"]), ("comment", ["hplip-ps", "pyppd"]))
        results["hplip-ps"] = ("current",)
        self.assertEqual(check.decide(results, ["pyppd"]), ("update", ["pyppd"]))
        results["pyppd"] = ("current",)
        self.assertEqual(check.decide(results, ["pyppd"]), ("close", []))
        self.assertEqual(check.decide(results, None), ("none", []))

    def test_unreadable_pins_do_not_block_other_sources(self):
        with TemporaryDirectory() as directory:
            elements = Path(directory)
            printer = elements / "printer-app"
            printer.mkdir()
            (printer / "hplip-ps.bst").write_bytes(b"\xff")
            (printer / "pyppd.bst").write_text("ref: release-1-1-0\n")
            results = check.compare(elements, Mock(), Mock(return_value=("1.1.0", "OpenPrinting")))

        self.assertEqual(results["hplip-ps"][0], "failed")
        self.assertEqual(results["hplip-hpps"][0], "failed")
        self.assertEqual(check.decide(results, ["pyppd"]), ("close", []))
        self.assertEqual(check.decide(results, ["hplip-ps"]), ("update", ["hplip-ps"]))

    def test_lookup_error_is_not_an_upstream_fallback(self):
        upstream = Mock(return_value=("1.1.0", "OpenPrinting"))
        results = check.compare(Path("elements"), Mock(side_effect=OSError), upstream)
        upstream.assert_called_once_with("pyppd")
        self.assertEqual(results.pop("pyppd")[0], "current")
        self.assertTrue(all(result[0] == "failed" for result in results.values()))

    @patch.object(check, "fetch")
    def test_fedora_release_without_updates(self, fetch):
        import xmlrpc.client

        fetch.side_effect = [
            b'{"updates": []}',
            xmlrpc.client.dumps(([{"nvr": "hplip-3.26.10-1.fc44"}],), methodresponse=True).encode(),
        ]
        self.assertEqual(check.fedora_version("hplip"), "3.26.10")
