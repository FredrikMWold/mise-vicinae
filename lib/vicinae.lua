local cmd = require("cmd")
local M = {}

local script = [=[
node --input-type=module <<'NODE'
import fs from "node:fs";
import { createHash } from "node:crypto";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { execFileSync } from "node:child_process";

const { HOME, XDG_DATA_HOME, ACTION, PACKAGES, RECEIPTS } = process.env;
const root = join(XDG_DATA_HOME || join(HOME, ".local/share"), "vicinae/extensions");
const marker = ".mise-vicinae";
const storeMarker = ".mise-vicinae-store";
const receipts = new Set(RECEIPTS.split("\n"));
const revision = ".mise-vicinae-tree";
const sources = new Map();
const trees = new Map();
const cache = join(process.env.XDG_CACHE_HOME || join(HOME, ".cache"), "mise-vicinae");
const names = new Set();
const store = "https://api.vicinae.com/v1/store";
let catalog;

function download(url, ...args) {
    return execFileSync("curl", ["-fsSL", "--proto", "=https", "--max-time", "60", ...args, url],
        { encoding: "utf8", maxBuffer: 16 * 1024 * 1024 });
}

function installStore(name, work, bundle) {
    if (!catalog) {
        catalog = [];
        for (let page = 1; ; page++) {
            const data = JSON.parse(download(`${store}/list?page=${page}&limit=500`));
            catalog.push(...data.extensions);
            if (!data.pagination.hasNext) break;
        }
    }
    const entry = catalog.find(ext => ext.name === name &&
        (!ext.platforms?.length || ext.platforms.includes("linux")));
    if (!entry || !entry.downloadUrl.startsWith(`${store}/`))
        throw new Error(`No Linux download for Vicinae Store extension: ${name}`);
    const archive = join(work, "extension.zip");
    download(entry.downloadUrl, "-o", archive);
    fs.mkdirSync(bundle);
    run(bundle, "bsdtar", "-xf", archive, "--strip-components", "1", "--no-same-owner");
}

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

function treeIds(repo) {
    const entries = execFileSync("git", ["-C", repo, "ls-tree", "-d", "HEAD"], { encoding: "utf8" });
    return new Map(entries.trimEnd().split("\n").map(line => {
        const [info, name] = line.split("\t");
        return [name, info.split(" ")[2]];
    }));
}

// Cache one directory listing per repository, keyed by the default branch tip.
function remoteTrees(origin) {
    const file = join(cache, createHash("sha256").update(origin).digest("hex"));
    const opts = { timeout: 10000, encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] };
    const head = execFileSync("git", ["ls-remote", origin, "HEAD"], opts).split(/\s/)[0];
    try {
        const saved = JSON.parse(fs.readFileSync(file, "utf8"));
        if (saved.head === head) return new Map(saved.entries);
    } catch {
        // No usable cache yet.
    }
    const temp = fs.mkdtempSync(join(tmpdir(), "mise-vicinae-status-"));
    try {
        execFileSync("git", ["clone", "--quiet", "--depth=1", "--filter=blob:none",
            "--no-checkout", origin, temp], opts);
        const entries = treeIds(temp);
        const actual = execFileSync("git", ["-C", temp, "rev-parse", "HEAD"], opts).trim();
        try {
            fs.mkdirSync(cache, { recursive: true });
            fs.writeFileSync(file, JSON.stringify({ head: actual, entries: [...entries] }));
        } catch {
            // A read-only cache should not suppress updates.
        }
        return entries;
    } finally {
        fs.rmSync(temp, { recursive: true, force: true });
    }
}

function upstream(origin, name) {
    if (!trees.has(origin)) {
        try {
            trees.set(origin, remoteTrees(origin));
        } catch {
            // A network failure is not evidence that a working installation needs replacement.
            trees.set(origin, new Map());
        }
    }
    return trees.get(origin).get(name);
}

function processBundle(pkg, work) {
    const parts = pkg.split("/");
    const name = parts.at(-1);
    const fromStore = parts.length === 2;
    const origin = `https://github.com/${parts[0]}/${parts[1]}.git`;
    const folder = fromStore ? `store.vicinae.${name}` : name;
    if (names.has(folder)) throw new Error(`Duplicate extension: ${folder}`);
    names.add(folder);
    const target = join(root, folder);
    const existing = fs.lstatSync(target, { throwIfNoEntry: false });
    const stamp = join(target, fromStore ? storeMarker : marker);
    if (ACTION === "uninstall") {
        if (!existing) return;
        if (!existing.isDirectory() || !fs.lstatSync(stamp, { throwIfNoEntry: false })?.isFile() ||
            fs.readFileSync(stamp, "utf8").trimEnd() !== pkg ||
            !fs.lstatSync(join(target, "package.json"), { throwIfNoEntry: false })?.isFile() ||
            JSON.parse(fs.readFileSync(join(target, "package.json"), "utf8")).name !== name)
            throw new Error(`Refusing to remove unverified Vicinae extension: ${target}`);
        fs.rmSync(target, { recursive: true });
        return;
    }
    // Prune checks the recorded installation, not whether it needs an update.
    if (ACTION === "status" && receipts.has(pkg)) {
        if (existing) console.log(pkg);
        return;
    }
    if (existing) {
        const managed = !fromStore && existing.isDirectory() && fs.existsSync(stamp);
        if (managed && fs.readFileSync(stamp, "utf8").trimEnd() !== pkg)
            throw new Error(`Different source already owns ${target}`);
        if (valid(target, name)) {
            if (ACTION === "status") {
                if (managed) {
                    const path = join(target, revision);
                    if (!fs.existsSync(path)) return;
                    const latest = upstream(origin, name);
                    if (latest && latest !== fs.readFileSync(path, "utf8")) return;
                }
                console.log(pkg);
                return;
            }
            if (!managed) return;
        } else if (!managed && ACTION !== "status") {
            throw new Error(`Refusing to replace unmanaged directory: ${target}`);
        }
    }
    if (ACTION === "status") return;

    const bundle = join(work, "bundle");
    if (fromStore) {
        installStore(name, work, bundle);
        fs.writeFileSync(join(bundle, storeMarker), pkg, { flag: "wx" });
    } else {
        if (!sources.has(origin)) {
            const checkout = join(work, `repo-${sources.size}`);
            run(work, "git", "clone", "--quiet", "--depth=1", origin, checkout);
            sources.set(origin, checkout);
            trees.set(origin, treeIds(checkout));
        }
        const tree = trees.get(origin).get(name);
        if (!tree) throw new Error(`Missing extension directory: ${pkg}`);
        const src = join(sources.get(origin), name);
        run(src, "npm", "ci", "--include=dev", "--no-audit", "--no-fund");
        run(src, "npm", "run", "build", "--", "--out", bundle);
        fs.writeFileSync(join(bundle, marker), pkg);
        fs.writeFileSync(join(bundle, revision), tree);
    }
    if (!valid(bundle, name)) throw new Error(`Invalid extension bundle: ${pkg}`);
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
    if (ACTION === "install" || ACTION === "upgrade") {
        fs.mkdirSync(root, { recursive: true });
        work = fs.mkdtempSync(join(root, "..", ".mise-vicinae-"));
    }
    for (const pkg of PACKAGES.split("\n").filter(Boolean)) {
        processBundle(pkg, work);
    }
} finally {
    if (work && !fs.existsSync(join(work, "previous"))) fs.rmSync(work, { recursive: true });
}
NODE
]=]

function M.run(action, ctx)
    local packages = {}
    local receipts = {}
    for _, pkg in ipairs(ctx.packages) do
        if not pkg.name:match("^store/[%w_-][%w_.-]*$") and
            not pkg.name:match("^[%w_-][%w_.-]*/[%w_-][%w_.-]*/[%w_-][%w_.-]*$") then
            error("Expected store/name or owner/repository/extension, got " .. pkg.name)
        end
        table.insert(packages, pkg.name)
        -- Unversioned installs have an empty version in mise's prune receipt;
        -- a normal "latest" request has no version.
        if pkg.version == "" then table.insert(receipts, pkg.name) end
    end
    return cmd.exec(script, { env = {
        ACTION = action, PACKAGES = table.concat(packages, "\n"),
        RECEIPTS = table.concat(receipts, "\n"), GIT_TERMINAL_PROMPT = "0",
    } })
end

return M
