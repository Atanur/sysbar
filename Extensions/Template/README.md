# My Extension

Made from the Sysbar extension template.

1. Copy this folder anywhere and rename it.
2. Change `id`, `name`, `description` and `author` in `manifest.json`. The id must stay the same once
   people use it: lowercase letters, digits, dots and dashes, such as `dev.yourname.weather`.
3. In Sysbar, open **Settings › Extensions**, click **Load Folder…** and choose this folder, then turn
   it on.
4. Open the Command Bar and type `hello`.

Edit `main.js` and save: Sysbar reloads it. `sysbar.d.ts` gives your editor completion and checks.
Everything else is in the guide: https://sysbar.atanur.dev/extensions/ and
https://github.com/Atanur/sysbar/tree/main/Extensions.

To use TypeScript, write `main.ts` and bundle it into one `main.js`, for example with
`npx esbuild main.ts --bundle --format=iife --target=es2022 --outfile=main.js`.
