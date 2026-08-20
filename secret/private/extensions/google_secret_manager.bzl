"""Module extension that walks a lockfile and instantiates per-secret repos plus a hub."""

load("//secret/private:util.bzl", "parse_lockfile", "secret_repo_name")
load("//secret/private/repo_rules:hub_repo.bzl", _hub_repo = "hub_repo")
load("//secret/private/repo_rules:secret_file.bzl", _secret_file = "secret_file")

def _google_secret_manager_impl(module_ctx):
    secret_repos = {}
    hub_names_seen = {}
    root_module_direct_deps = []
    root_module_direct_dev_deps = []

    for module in module_ctx.modules:
        for from_file in module.tags.from_file:
            if from_file.name in hub_names_seen:
                fail("duplicate hub repo name {!r} in google_secret_manager.from_file".format(from_file.name))
            hub_names_seen[from_file.name] = True
            if from_file.dev_dependency:
                root_module_direct_dev_deps.append(from_file.name)
            else:
                root_module_direct_deps.append(from_file.name)

            content = module_ctx.read(module_ctx.path(from_file.lockfile))
            deps = parse_lockfile(content)

            for _project_alias, project_block in deps.items():
                gcp_project = project_block["project"]
                for _target_alias, secret_info in project_block["secrets"].items():
                    repo = secret_repo_name(gcp_project, secret_info["name"], secret_info["version"])
                    args = {
                        "name": repo,
                        "project": gcp_project,
                        "secret": secret_info["name"],
                        "version": secret_info["version"],
                    }
                    if "sha256" in secret_info:
                        args["sha256"] = secret_info["sha256"]
                    if repo not in secret_repos:
                        secret_repos[repo] = args
                    elif args != secret_repos[repo]:
                        fail("secret {}/{} version {} requested twice with different arguments".format(
                            gcp_project,
                            secret_info["name"],
                            secret_info["version"],
                        ))

            _hub_repo(
                name = from_file.name,
                lockfile = from_file.lockfile,
            )

    for args in secret_repos.values():
        _secret_file(**args)

    return module_ctx.extension_metadata(
        root_module_direct_deps = root_module_direct_deps,
        root_module_direct_dev_deps = root_module_direct_dev_deps,
        reproducible = True,
    )

_from_file_attrs = {
    "name": attr.string(
        mandatory = True,
        doc = "Name of the hub repository (e.g. 'google_secrets').",
    ),
    "lockfile": attr.label(
        mandatory = True,
        doc = "JSON lockfile describing secrets to fetch.",
    ),
    "dev_dependency": attr.bool(
        doc = "If true, this dep is hidden from non-root modules / --ignore_dev_dependency.",
    ),
}

_from_file_tag = tag_class(attrs = _from_file_attrs)

google_secret_manager = module_extension(
    implementation = _google_secret_manager_impl,
    tag_classes = {
        "from_file": _from_file_tag,
    },
    doc = """Fetches Google Secret Manager values into the build graph.

For each `from_file(name = "google_secrets", lockfile = "@//data/secrets:secrets.json")` tag,
generates a hub repo `@google_secrets` with sub-packages per project alias and `alias` targets
per secret. Consumers depend on `@google_secrets//<project_alias>:<secret_alias>` as file targets.
""",
)
