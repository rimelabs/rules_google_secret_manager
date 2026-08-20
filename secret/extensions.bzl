"""Public surface: module extension for declaring Secret Manager fetches."""

load(
    "//secret/private/extensions:google_secret_manager.bzl",
    _google_secret_manager = "google_secret_manager",
)

google_secret_manager = _google_secret_manager
