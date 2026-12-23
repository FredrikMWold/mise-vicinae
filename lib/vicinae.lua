local cmd = require("cmd")
local M = {}

local script = [=[
node --input-type=module <<'NODE'
import fs from "node:fs";
import { join } from "node:path";
import { execFileSync } from "node:child_process";

const { HOME, XDG_DATA_HOME, ACTION, PACKAGES } = process.env;
const root = join(XDG_DATA_HOME || join(HOME, ".local/share"), "vicinae/extensions");
const marker = ".mise-vicinae";
const sources = new Map();
const names = new Set();

function valid(dir, name) {
    try {
        const manifest = JSON.parse(fs.readFileSync(join(dir, "package.json"), "utf8"));
        return manifest.name === name && manifest.commands.length > 0 &&
            manifest.commands.every(cmd => fs.statSync(join(dir, cmd.name + ".js")).isFile());
    } catch {
        return false;
    }
}

function run(cwd, command, ...args) {
    execFileSync(command, args, { cwd, stdio: ["ignore", "ignore", "inherit"] });
}

function install(pkg, work) {
    const [owner, repo, name] = pkg.split("/");
    const origin = `https://github.com/${owner}/${repo}.git`;
    const target = join(root, name);
    const existing = fs.lstatSync(target, { throwIfNoEntry: false });
    if (existing) {
        const stamp = join(target, marker);
        const managed = existing.isDirectory() && fs.existsSync(stamp);
        if (managed && fs.readFileSync(stamp, "utf8") !== pkg)
            throw new Error(`Different source already owns ${target}`);
        if (valid(target, name)) {
            if (ACTION === "status") console.log(pkg);
            if (ACTION !== "upgrade" || !managed) return;
        } else if (!managed && ACTION !== "status") {
            throw new Error(`Refusing to replace unmanaged directory: ${target}`);
        }
    }
    if (ACTION === "status") return;

    if (!sources.has(origin)) {
        const checkout = join(work, `repo-${sources.size}`);
        run(work, "git", "clone", "--quiet", "--depth=1", origin, checkout);
        sources.set(origin, checkout);
    }
    const src = join(sources.get(origin), name);
    const bundle = join(work, "bundle");
    run(src, "npm", "ci", "--include=dev", "--no-audit", "--no-fund");
    run(src, "npm", "run", "build", "--", "--out", bundle);
    if (!valid(bundle, name)) throw new Error(`Invalid extension bundle: ${pkg}`);
    fs.writeFileSync(join(bundle, marker), pkg);
    const backup = join(work, "previous");
    if (existing) fs.renameSync(target, backup);
    try {
        fs.renameSync(bundle, target);
    } catch (error) {
        if (existing) fs.renameSync(backup, target);
        throw error;
    }
    if (existing) fs.rmSync(backup, { recursive: true });
}

let work;
try {
    if (ACTION !== "status") {
        fs.mkdirSync(root, { recursive: true });
        work = fs.mkdtempSync(join(root, "..", ".mise-vicinae-"));
    }
    for (const pkg of PACKAGES.split("\n").filter(Boolean)) {
        const name = pkg.split("/")[2];
        if (names.has(name)) throw new Error(`Duplicate extension: ${name}`);
        names.add(name);
        install(pkg, work);
    }
} finally {
    if (work && !fs.existsSync(join(work, "previous"))) fs.rmSync(work, { recursive: true });
}
NODE
]=]

function M.run(action, ctx)
    local packages = {}
    for _, pkg in ipairs(ctx.packages) do
        if not pkg.name:match("^[%w_-][%w_.-]*/[%w_-][%w_.-]*/[%w_-][%w_.-]*$") then
            error("Expected owner/repository/extension, got " .. pkg.name)
        end
        table.insert(packages, pkg.name)
    end
    return cmd.exec(script, { env = {
        ACTION = action, PACKAGES = table.concat(packages, "\n"), GIT_TERMINAL_PROMPT = "0",
    } })
end

return M
