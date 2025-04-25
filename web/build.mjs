import { build } from "esbuild";
import { transformAsync } from "@babel/core";
import linker from "@angular/compiler-cli/linker/babel";
import { readFile, copyFile } from "node:fs/promises";
const root = "../backend/wwwroot/";
await build({
  entryPoints: ["out/main.js"],
  bundle: true,
  minify: true,
  define: { ngDevMode: "false" },
  outfile: root + "app.js",
  plugins: [
    {
      name: "angular-linker",
      setup(builder) {
        builder.onLoad({ filter: /\.mjs$/ }, async ({ path }) => {
          const source = await readFile(path, "utf8");
          if (!source.includes("ɵɵngDeclare")) return;
          const result = await transformAsync(source, {
            filename: path,
            plugins: [linker],
            configFile: false,
            babelrc: false,
          });
          return { contents: result.code, loader: "js" };
        });
      },
    },
  ],
});
for (const file of ["index.html", "style.css"])
  await copyFile("src/" + file, root + file);
