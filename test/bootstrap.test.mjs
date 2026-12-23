import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";

test("bootstrap installs once and preserves the working bundle on a bad upgrade", t => {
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
    const read = () => fs.readFileSync(join(bundle, "main.js"), "utf8");
    bootstrap("apply");
    assert.equal(read(), "first");
    commit("second");
    bootstrap("apply");
    assert.equal(read(), "first");
    bootstrap("upgrade");
    assert.equal(read(), "second");
    commit("");
    assert.throws(() => bootstrap("upgrade"), /Invalid extension bundle/);
    assert.equal(read(), "second");
});
