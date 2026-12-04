# Bundled spelling files

These files are embedded in `rNotes.exe` and unpacked into
`rNotes\lib\editor\spell` at startup. They are not loaded from the network.

| File | What it is |
| --- | --- |
| `nspell.js` | nspell 2.1.5, bundled for the browser (IIFE, minified) |
| `spell.js` | the page-side checker: markdown scan, underlines, F2, menu |
| `en_US.aff` / `en_US.dic` | the English Hunspell dictionary |
| `freq.txt` | top 20,000 English words, used only to rank suggestions |
| `LICENSE.txt` | the licences of the three upstream projects |

## Rebuilding nspell.js

```
npm install nspell@2.1.5 esbuild
npx esbuild node_modules/nspell/lib/index.js \
  --bundle --format=iife --global-name=nspell --minify \
  --outfile=assets/spell/nspell.js
```

## Refreshing the dictionary

Download `index.aff` and `index.dic` from
`https://github.com/wooorm/dictionaries/tree/main/dictionaries/en` and save
them as `en_US.aff` and `en_US.dic`.

## Refreshing the frequency list

Take the top 20,000 lines of `en_50k.txt` from
`https://github.com/hermitdave/FrequencyWords` (`content/2018/en/en_50k.txt`),
keep the first word of each line, lowercase it and drop duplicates, then save
one word per line as `freq.txt`.

After replacing any of these files, bump `MonacoAssets.Version` in
`MonacoAssets.cs` so an installed copy unpacks the new set.
