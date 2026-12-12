"""Walking-skeleton placeholder. Feature 001 replaces this with REQ-ID-tagged tests."""

import importlib

import pytest

import my_app


def test_package_imports() -> None:
    assert importlib.import_module("my_app") is not None


def test_main_prints_greeting(capsys: pytest.CaptureFixture[str]) -> None:
    my_app.main()
    assert capsys.readouterr().out.strip() == "Hello from my-app!"
