local vicinae = require("vicinae")

function PLUGIN:PackageInstall(ctx)
    if not ctx.dry_run then vicinae.run("install", ctx) end
end
