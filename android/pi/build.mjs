// Bundle just the upstream Pi loop and the corresponding pi-ai utilities.
// No Node APIs, provider registry, extension loader or developer tools on the phone.
import { build } from "esbuild";
import { mkdirSync, copyFileSync } from "node:fs";
import { resolve } from "node:path";
const packages = resolve("node_modules/@earendil-works");
const out = resolve("../app/build/generated/pi");
mkdirSync(out,{recursive:true});
const result = await build({
  entryPoints:["agent.mjs"], bundle:true, minify:true, platform:"browser",
  target:"es2020", format:"iife", outfile:out+"/pi.js", metafile:true,
  plugins:[{name:"pi-mobile",setup(b) {
    b.onResolve({filter:/^@earendil-works\/pi-agent-core$/}, () => ({
      path:packages+"/pi-agent-core/dist/agent-loop.js"
    }));
    b.onResolve({filter:/^@earendil-works\/pi-ai$/}, () => ({
      path:"pi-utils", namespace:"mobile"
    }));
    b.onLoad({filter:/.*/,namespace:"mobile"},()=>({
      resolveDir:packages+"/pi-ai/dist/utils",
      contents:["identity","transcript","validation","event-stream"].map(file =>
        'export * from "./'+file+'.js";').join("\n")
    }));
  }}]
});
copyFileSync("LICENSE.pi",out+"/pi-LICENSE.txt");
copyFileSync(packages+"/pi-schema/THIRD_PARTY_NOTICES/typebox-LICENSE",out+"/typebox-LICENSE.txt");
console.log("Pi mobile bundle",Object.values(result.metafile.outputs)[0].bytes,"bytes");
