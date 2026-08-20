"""Public surface: per-secret repo rule (rarely used directly; prefer the extension)."""

load(
    "//secret/private/repo_rules:secret_file.bzl",
    _secret_file = "secret_file",
)

secret_file = _secret_file
