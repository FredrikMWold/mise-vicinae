local vicinae = require("vicinae")

function PLUGIN:PackageInstalled(ctx)
    local installed = {}
    for name in vicinae.run("status", ctx):gmatch("[^\r\n]+") do
        installed[name] = true
    end
    local results = {}
    for _, pkg in ipairs(ctx.packages) do
        table.insert(results, { name = pkg.name, state = installed[pkg.name] and "installed" or "missing" })
    end
    return { packages = results }
end
