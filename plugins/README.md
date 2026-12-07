# The Cornerplay plugin store

`index.json` here is the list Cornerplay shows under Settings > Advanced > Plugins > Plugin store.
To add a plugin, open a pull request that adds an entry:

```json
{"name": "short-games", "title": "Short games", "description": "A Home row of games played under two hours",
 "author": "you", "version": "1.0", "url": "https://github.com/you/short-games/releases/download/v1.0/short-games.zip",
 "sha256": "<sha256sum of that file>", "homepage": "https://github.com/you/short-games"}
```

- `name`: lowercase letters, digits, `-` and `_`; it becomes the plugin's folder.
- `url`: an https link to a `.zip` (with `plugin.py` at its top or in one folder) or to a plain `plugin.py`.
- `sha256`: of exactly that file. Cornerplay refuses a download that does not match.
- A new version needs a new `version`, `url` and `sha256`.

Plugins run with the rights of whoever switches them on, so every entry is read before it is merged.
See `cornerplay/plugins.py` for what a plugin can do.
