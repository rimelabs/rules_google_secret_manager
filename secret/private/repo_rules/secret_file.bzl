"""Repo rule that fetches a single secret from Google Secret Manager."""

load("//secret/private:util.bzl", "secret_access_url")

def _secret_file_impl(repository_ctx):
    project = repository_ctx.attr.project
    secret = repository_ctx.attr.secret
    version = repository_ctx.attr.version

    repository_ctx.report_progress(
        "Fetching gsm://{}/{}/{}".format(project, secret, version),
    )

    url = secret_access_url(project, secret, version)

    # Bazel attaches the bearer token via the credential helper configured in
    # .bazelrc for secretmanager.googleapis.com. Integrity comes from HTTPS +
    # version pinning; we deliberately do not pass sha256 here so the envelope
    # never lands in Bazel's repository content cache.
    repository_ctx.download(
        url = url,
        output = "_envelope.json",
    )

    envelope = json.decode(repository_ctx.read("_envelope.json"))
    if "payload" not in envelope or "data" not in envelope["payload"]:
        fail("malformed Secret Manager response: missing payload.data field")

    repository_ctx.file("_payload.b64", envelope["payload"]["data"])

    # Pipe base64-decoded bytes straight to the file; never route through a
    # Starlark string, which could mangle non-UTF-8 binary secrets.
    decoded = repository_ctx.execute(["sh", "-c", "base64 -d _payload.b64 > secret"])
    if decoded.return_code != 0:
        fail("base64 decode failed: {}".format(decoded.stderr))

    if repository_ctx.attr.sha256:
        sha = repository_ctx.execute(["sha256sum", "secret"])
        if sha.return_code != 0:
            fail("sha256 verification failed: {}".format(sha.stderr))
        got = sha.stdout.split(" ", 1)[0]
        if got != repository_ctx.attr.sha256:
            fail("decoded payload sha256 mismatch: lockfile = {}, got = {}".format(
                repository_ctx.attr.sha256,
                got,
            ))

    repository_ctx.delete("_envelope.json")
    repository_ctx.delete("_payload.b64")

    repository_ctx.file(
        "BUILD.bazel",
        "exports_files([\"secret\"], visibility = [\"//visibility:public\"])\n",
    )

secret_file = repository_rule(
    implementation = _secret_file_impl,
    attrs = {
        "project": attr.string(
            mandatory = True,
            doc = "GCP project ID owning the secret.",
        ),
        "secret": attr.string(
            mandatory = True,
            doc = "Secret Manager secret name.",
        ),
        "version": attr.string(
            mandatory = True,
            doc = "Numeric version of the secret. 'latest' is rejected.",
        ),
        "sha256": attr.string(
            doc = "Optional SHA-256 of the decoded payload for integrity verification.",
        ),
    },
    environ = [
        "GOOGLE_APPLICATION_CREDENTIALS",
        "CLOUDSDK_CONFIG",
        "GOOGLE_OAUTH_ACCESS_TOKEN",
    ],
    doc = "Fetches a single Google Secret Manager value as a file named 'secret'.",
)
