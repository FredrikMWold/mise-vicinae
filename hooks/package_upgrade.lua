local vicinae = require("vicinae")

function PLUGIN:PackageUpgrade(ctx)
    if not ctx.dry_run then vicinae.run("upgrade", ctx) end
end
