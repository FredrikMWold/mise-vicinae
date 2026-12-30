local vicinae = require("vicinae")

function PLUGIN:PackageUninstall(ctx)
    if not ctx.dry_run then vicinae.run("uninstall", ctx) end
end
