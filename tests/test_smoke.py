"""Walking-skeleton placeholder. Feature 001 replaces this with REQ-ID-tagged tests."""

import importlib


def test_package_imports() -> None:
    assert importlib.import_module("my_app") is not None
