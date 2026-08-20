# rules_google_secret_manager

Bazel rules for fetching [Google Secret Manager](https://cloud.google.com/secret-manager)
values into the build graph as file targets.

Secrets are declared in a JSON lockfile that pins `(project, secret, version)`
triples. A module extension reads the lockfile and materializes one external
repository per unique secret version, plus a "hub" repository that exposes each
secret as an `alias` target. Two lockfiles referencing the same secret version
share a single fetch.

## Setup

`MODULE.bazel`:

```starlark
bazel_dep(name = "rules_google_secret_manager", version = "0.1.0")

google_secret_manager = use_extension(
    "@rules_google_secret_manager//secret:extensions.bzl",
    "google_secret_manager",
)
google_secret_manager.from_file(
    name = "google_secrets",
    lockfile = "//:secrets.json",
)
use_repo(google_secret_manager, "google_secrets")
```

### Credentials

The repository rule calls the Secret Manager REST API via
`repository_ctx.download`, so Bazel must be configured with a
[credential helper](https://bazel.build/reference/command-line-reference#flag--credential_helper)
that attaches an OAuth bearer token for `secretmanager.googleapis.com`, e.g. in
`.bazelrc`:

```
common --credential_helper=secretmanager.googleapis.com=%workspace%/tools/credential-helper
```

Any helper that emits `Authorization: Bearer <token>` from Application Default
Credentials works, for example [tweag/credential-helper](https://github.com/tweag/credential-helper).
The calling identity needs the `secretmanager.versions.access` permission
(roles/secretmanager.secretAccessor) on the referenced secrets.

## Lockfile schema

```json
{
  "<project_alias>": {
    "project": "<gcp-project-id>",
    "secrets": {
      "<target_alias>": {
        "name": "<gcp-secret-name>",
        "version": "<numeric-version>",
        "sha256": "<optional hex sha256 of the decoded payload>"
      }
    }
  }
}
```

- `version` must be a pinned numeric version; `latest` is rejected so builds
  stay reproducible.
- `sha256`, when present, is verified against the decoded payload after
  download. It is deliberately **not** passed to `repository_ctx.download`, so
  the response envelope never lands in Bazel's repository content cache.

## Consuming secrets

Each project alias becomes a sub-package of the hub repository, and each secret
alias becomes a file target:

```starlark
genrule(
    name = "example",
    srcs = ["@google_secrets//<project_alias>:<target_alias>"],
    ...
)
```

Payloads are written verbatim (base64-decoded outside of Starlark), so binary
secrets are preserved byte-for-byte.

## Caveats

- The repository rule shells out to `sh`, `base64`, and `sha256sum`, so it
  requires a POSIX host (Linux or macOS).
- Secret payloads are stored in Bazel's external repository directories on
  disk, like any other fetched repository content.

## License

Apache-2.0. `secret/private/url_encoding.bzl` is copied from
[rules_gcs](https://github.com/modusinc/rules_gcs), also Apache-2.0; see its
file header for the original copyright notices.
