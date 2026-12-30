import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";

test("store bundles keep native IDs and updates, and invalid downloads never activate", t => {
    const home = fs.mkdtempSync(join(tmpdir(), "mise-vicinae-store-"));
    t.after(() => fs.rmSync(home, { recursive: true, force: true }));
    const env = { HOME: home, PATH: `${home}:${process.env.PATH}`, XDG_DATA_HOME: join(home, "data") };
    const run = (cmd, ...args) => execFileSync(cmd, args, { cwd: home, env, stdio: "pipe" });
    const bootstrap = (action, name) => run("mise", "bootstrap", "packages", action, "-y", `vicinae:store/${name}`);
    const root = join(home, "data/vicinae/extensions");
    const target = join(root, "store.vicinae.example");
    fs.mkdirSync(join(home, "example"));
    fs.writeFileSync(join(home, "example/package.json"), '{"name":"example","commands":[{"name":"main"}]}');
    fs.writeFileSync(join(home, "example/main.js"), "original");
    run("bsdtar", "--format=zip", "-cf", "bundle.zip", "example");
    const curl = join(home, "curl");
    fs.writeFileSync(curl, `#!/bin/sh
while [ "$#" -gt 1 ]; do
    if [ "$1" = "-o" ]; then cp "$HOME/bundle.zip" "$2"; exit $?; fi
    shift
done
echo '{"pagination":{"hasNext":false},"extensions":[{"name":"example","downloadUrl":"https://api.vicinae.com/v1/store/test/example/download"},{"name":"wrong","downloadUrl":"https://api.vicinae.com/v1/store/test/wrong/download"}]}'
`, { mode: 0o755 });
    run("mise", "plugins", "link", "vicinae", join(import.meta.dirname, ".."));
    assert.throws(() => bootstrap("apply", "wrong"), /Invalid extension bundle/);
    assert.equal(fs.existsSync(join(root, "store.vicinae.wrong")), false);
    bootstrap("apply", "example");
    assert.equal(fs.existsSync(join(target, ".mise-vicinae")), false);
    fs.writeFileSync(join(target, "main.js"), "updated by Vicinae");
    fs.writeFileSync(curl, "#!/bin/sh\nexit 1\n");
    bootstrap("apply", "example");
    bootstrap("upgrade", "example");
    assert.equal(fs.readFileSync(join(target, "main.js"), "utf8"), "updated by Vicinae");
    const prune = flag => run("mise", "bootstrap", "packages", "prune", "-m", "vicinae", flag);
    const stamp = join(target, ".mise-vicinae-store");
    assert.match(prune("--dry-run").toString(), /remove vicinae:store\/example/);
    fs.unlinkSync(stamp);
    assert.throws(() => prune("--yes"), /Refusing to remove unverified/);
    assert.ok(fs.existsSync(target));
    fs.writeFileSync(stamp, "store/example");
    fs.renameSync(target, join(home, "backup"));
    fs.symlinkSync(join(home, "backup"), target);
    assert.throws(() => prune("--yes"), /Refusing to remove unverified/);
    fs.unlinkSync(target);
    fs.renameSync(join(home, "backup"), target);
    const config = join(home, ".config/mise/config.toml");
    fs.mkdirSync(join(home, ".config/mise"), { recursive: true });
    const hook = '[bootstrap.hooks.final]\nrun = ["mise bootstrap packages prune --manager vicinae --yes"]\n';
    fs.writeFileSync(config, hook + '[bootstrap.packages]\n"vicinae:store/example" = "latest"\n');
    run("mise", "bootstrap", "--only", "final-hook");
    assert.ok(fs.existsSync(target));
    fs.writeFileSync(config, hook);
    run("mise", "bootstrap", "--only", "final-hook", "--dry-run");
    assert.ok(fs.existsSync(target));
    run("mise", "bootstrap", "--only", "final-hook");
    assert.equal(fs.existsSync(target), false);
    assert.equal(prune("--dry-run").toString(), "");
});

test("bootstrap updates only changed GitHub bundles and preserves working builds on failure", t => {
    const home = fs.mkdtempSync(join(tmpdir(), "mise-vicinae-test-"));
    t.after(() => fs.rmSync(home, { recursive: true, force: true }));
    const env = {
        HOME: home, PATH: process.env.PATH, XDG_DATA_HOME: join(home, "data"),
        GIT_CONFIG_NOSYSTEM: "1", npm_config_offline: "true",
    };
    const run = (cmd, ...args) => execFileSync(cmd, args, { cwd: home, env, stdio: "pipe" });
    const repo = join(home, "repo");
    const src = join(repo, "example");
    const bundle = join(home, "data/vicinae/extensions/example");
    const pkg = "vicinae:example/extensions/example";
    const bootstrap = action => run("mise", "bootstrap", "packages", action, "-y", pkg);
    const status = () => run("mise", "bootstrap", "packages", "status", "--json").toString();
    const git = (...args) => run("git", "-C", repo, ...args);
    const commit = content => {
        fs.writeFileSync(join(src, "main.js"), content);
        git("add", ".");
        git("-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "-m", "fixture");
    };

    fs.mkdirSync(src, { recursive: true });
    git("init");
    run("git", "config", "--global", `url.file://${repo}.insteadOf`, "https://github.com/example/extensions.git");
    fs.writeFileSync(join(src, "package.json"), JSON.stringify({
        name: "example", commands: [{ name: "main" }], scripts: { build: "node build.mjs" },
    }));
    fs.writeFileSync(join(src, "package-lock.json"), '{"lockfileVersion":3,"packages":{"":{}}}');
    fs.writeFileSync(join(src, "build.mjs"), `
        import fs from "node:fs";
        const out = process.argv.at(-1);
        fs.mkdirSync(out);
        fs.copyFileSync("package.json", out + "/package.json");
        if (fs.statSync("main.js").size) fs.copyFileSync("main.js", out + "/main.js");
    `);
    commit("first");
    run("mise", "plugins", "link", "vicinae", join(import.meta.dirname, ".."));
    fs.writeFileSync(join(home, ".mise.toml"), `[bootstrap.packages]\n"${pkg}" = "latest"\n`);
    run("mise", "trust");
    const read = () => fs.readFileSync(join(bundle, "main.js"), "utf8");
    bootstrap("apply");
    assert.equal(read(), "first");
    assert.match(status(), /"installed"/);
    fs.writeFileSync(join(repo, "README.md"), "unrelated");
    commit("first");
    assert.match(status(), /"installed"/);
    commit("second");
    assert.match(status(), /"missing"/);
    bootstrap("apply");
    assert.equal(read(), "second");
    assert.match(status(), /"installed"/);
    fs.unlinkSync(join(bundle, ".mise-vicinae-tree"));
    fs.unlinkSync(join(bundle, ".mise-vicinae"));
    assert.match(status(), /"installed"/);
    fs.writeFileSync(join(bundle, ".mise-vicinae"), "example/extensions/example\n");
    assert.match(status(), /"missing"/);
    bootstrap("apply");
    assert.match(status(), /"installed"/);
    fs.writeFileSync(join(bundle, "main.js"), "local");
    bootstrap("upgrade");
    assert.equal(read(), "second");
    commit("");
    assert.throws(() => bootstrap("apply"), /Invalid extension bundle/);
    assert.equal(read(), "second");
    fs.renameSync(repo, join(home, "offline"));
    assert.match(status(), /"installed"/);
    const prune = flag => run("mise", "bootstrap", "packages", "prune", "-m", "vicinae", flag);
    assert.equal(prune("--dry-run").toString(), "");
    fs.renameSync(join(home, "offline"), repo);
    fs.writeFileSync(join(home, ".mise.toml"), "[bootstrap.packages]\n");
    run("mise", "trust");
    assert.match(prune("--dry-run").toString(), /remove vicinae:example\/extensions\/example/);
    assert.equal(read(), "second");
    fs.writeFileSync(join(bundle, ".mise-vicinae"), "other/repo/example");
    assert.throws(() => prune("--yes"), /Refusing to remove unverified/);
    fs.writeFileSync(join(bundle, ".mise-vicinae"), "example/extensions/example");
    prune("--yes");
    assert.equal(fs.existsSync(bundle), false);
});
