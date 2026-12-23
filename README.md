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
keeps updates under Vicinae's control. Status checks work offline. Installing
a store extension does not configure its external tools or accounts.

Each `owner/repository/extension` names a top-level directory on the default
branch. Its `package.json` name must match the directory. The provider runs
`npm ci` and `npm run build -- --out <directory>` in a temporary checkout,
so the extension needs a lockfile and a compatible build script. Only declare
repositories you trust to run code as your user.

`mise bootstrap` installs missing bundles under `$XDG_DATA_HOME/vicinae/extensions`
(default `~/.local/share/vicinae/extensions`). A valid existing bundle is left
alone. `mise bootstrap packages upgrade --manager vicinae` rebuilds only GitHub bundles
installed by this provider. Builds must include every declared command before
replacing the previous bundle. Removing a declaration does not delete files.

Run the offline integration test with `node --test`.
