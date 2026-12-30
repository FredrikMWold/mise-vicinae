# mise-vicinae

Install Vicinae extensions from the official store or a trusted GitHub repository with mise bootstrap.
Requires Linux, Git, Node.js and npm. Install Vicinae separately.

```toml
[bootstrap.plugins]
vicinae = "https://github.com/FredrikMWold/mise-vicinae"

[bootstrap.packages]
"vicinae:store/pass" = "latest"
"vicinae:store/mise" = "latest"
"vicinae:FredrikMWold/custom-vicinae-extensions/git-editor" = "latest"
```

`store/name` downloads a prebuilt Linux bundle from Vicinae's catalog using
`curl` and `bsdtar` (libarchive). The native `store.vicinae.name` directory
keeps updates under Vicinae's control. Store status checks work offline. Installing
a store extension does not configure its external tools or accounts.

Each `owner/repository/extension` names a top-level directory on the default
branch. Its `package.json` name must match the directory. The provider runs
`npm ci` and `npm run build -- --out <directory>` in a temporary checkout,
so the extension needs a lockfile and a compatible build script. Only declare
repositories you trust to run code as your user.

`mise bootstrap` installs missing bundles under `$XDG_DATA_HOME/vicinae/extensions`
(default `~/.local/share/vicinae/extensions`). For managed GitHub bundles,
`.mise-vicinae` identifies the source and `.mise-vicinae-tree` records the Git
tree of the extension directory. Status checks the default branch with Git and
caches directory IDs per repository revision. Changes outside the extension
do not trigger an update. If the remote is unreachable, versioned bundles
are treated as installed.

Mise only accepts installed or missing, so outdated and unversioned managed
bundles report missing. Use `mise bootstrap packages apply` to rebuild them;
`packages upgrade` skips packages reported missing. Builds must include every
declared command before replacing the previous bundle. Valid unmanaged bundles are left alone. To opt one in,
put its exact `owner/repository/extension` in `.mise-vicinae` inside the bundle.
The next apply will replace that directory, including any local edits.

## Removing extensions

After removing a declaration, preview `mise bootstrap packages prune --manager vicinae --dry-run`.
Remove `--dry-run` to uninstall. A full bootstrap only does this if configured
with a prune hook. Mise must have an install receipt. The provider also checks
the manifest and source marker (`.mise-vicinae` for GitHub, `.mise-vicinae-store`
for new Store installs). An outdated bundle still qualifies. Missing markers,
including after a native Store replacement, mismatched sources and symlinks
stop removal. Existing Store installations are not adopted automatically.

Run the offline integration test with `node --test`.
