"""Shared helpers for the Secret Manager extension and repo rules."""

load(":url_encoding.bzl", "url_encode")

# Characters allowed in a repo-rule name.
_ALLOWED_REPO_NAME_CHARS = \
    "ABCDEFGHIJKLMNOPQRSTUVWXYZ" + \
    "abcdefghijklmnopqrstuvwxyz" + \
    "0123456789-._"

def secret_repo_name(project, secret, version):
    """Stable, dedupable name for the per-secret external repo.

    Mirrors the `o_<bucket>_<urlencoded_path>` convention from rules_gcs's
    `object_repo_name`. Repos with the same (project, secret, version) tuple
    must produce the same name so that two `from_file` lockfiles referencing
    the same secret share a single fetch.
    """
    parts = "{}_{}_{}".format(project, secret, version)
    return "google_secret_manager_" + url_encode(parts, escape = "_", unreserved = _ALLOWED_REPO_NAME_CHARS)

def parse_lockfile(content):
    """Parse a Secret Manager lockfile.

    Schema:
      {
        "<project_alias>": {
          "project": "<gcp-project-id>",
          "secrets": {
            "<target_alias>": {
              "name": "<gcp-secret-name>",
              "version": "<numeric-version>"
            }
          }
        }
      }

    Returns a dict keyed by project_alias, with values:
      {
        "project": "...",
        "secrets": {
          "<target_alias>": {"name": "...", "version": "..."}
        }
      }
    """
    parsed = json.decode(content)
    if type(parsed) != type({}):
        fail("Secret Manager lockfile must be a JSON object at the top level, got {}".format(type(parsed)))

    out = {}
    for project_alias, project_block in parsed.items():
        if type(project_block) != type({}):
            fail("lockfile entry {!r}: expected an object, got {}".format(project_alias, type(project_block)))
        if "project" not in project_block:
            fail("lockfile entry {!r}: missing required field 'project'".format(project_alias))
        if "secrets" not in project_block:
            fail("lockfile entry {!r}: missing required field 'secrets'".format(project_alias))

        gcp_project = project_block["project"]
        secrets_block = project_block["secrets"]
        if type(secrets_block) != type({}):
            fail("lockfile entry {!r}: 'secrets' must be an object, got {}".format(project_alias, type(secrets_block)))

        secrets = {}
        for target_alias, secret_info in secrets_block.items():
            if type(secret_info) != type({}):
                fail("lockfile entry {!r}/{!r}: expected an object, got {}".format(project_alias, target_alias, type(secret_info)))
            for required in ("name", "version"):
                if required not in secret_info:
                    fail("lockfile entry {!r}/{!r}: missing required field {!r}".format(project_alias, target_alias, required))
            version = secret_info["version"]
            if version == "latest":
                fail("lockfile entry {!r}/{!r}: version 'latest' is not allowed; pin a numeric version".format(project_alias, target_alias))
            if not _is_numeric_string(version):
                fail("lockfile entry {!r}/{!r}: version must be a numeric string, got {!r}".format(project_alias, target_alias, version))
            secrets[target_alias] = {
                "name": secret_info["name"],
                "version": version,
            }
        out[project_alias] = {
            "project": gcp_project,
            "secrets": secrets,
        }
    return out

def _is_numeric_string(s):
    if type(s) != type(""):
        return False
    if not s:
        return False
    for c in s.elems():
        if c not in "0123456789":
            return False
    return True

def secret_access_url(project, secret, version):
    """Build the SecretManager.access HTTPS URL for a (project, secret, version) triple."""
    return "https://secretmanager.googleapis.com/v1/projects/{project}/secrets/{secret}/versions/{version}:access".format(
        project = url_encode(project),
        secret = url_encode(secret),
        version = url_encode(version),
    )
