# vide-autocomplete.nvim

A [blink.cmp](https://github.com/saghen/blink.cmp) source that adds autocomplete
for [Vide](https://centau.github.io/vide/)'s declarative `create` syntax in
Roblox `luau`/`lua` files:

- Inside a `create "..."` string → completes **instance class names**
  (`Frame`, `TextButton`, …).
- At a key slot inside `create "Frame" { … }` → completes that class's
  **assignable properties and events**, with the full inheritance chain resolved
  and `ReadOnly`/`Hidden`/`NotScriptable` members filtered out.
  - Properties insert as `Name = $0`.
  - Events insert as `Name = function(args)\n\t$0\nend`.

Class/property data comes from the Roblox API dump
([MaximumADHD/Roblox-Client-Tracker](https://github.com/MaximumADHD/Roblox-Client-Tracker)),
downloaded and cached on first use.

## Requirements

- Neovim 0.10+
- [blink.cmp](https://github.com/saghen/blink.cmp)
- `curl` — used once to download the Roblox API dump.

## Install & register

This is a blink source, so installing the plugin isn't enough — you also register
it in your blink `sources`. With [lazy.nvim](https://github.com/folke/lazy.nvim),
add it as a dependency of blink and wire up the source:

```lua
{
  "saghen/blink.cmp",
  dependencies = { "unsigned-rbx/vide-autocomplete.nvim" },
  opts = {
    sources = {
      default = { "lsp", "path", "snippets", "buffer", "vide" },
      providers = {
        vide = { name = "Vide", module = "vide.source" },
      },
    },
  },
}
```

The source only returns items in `luau`/`lua` buffers (via its `enabled()`), so
it's inert everywhere else.

## Commands

- `:VideUpdateApiDump` — re-download the Roblox API dump (e.g. after a Roblox
  update). The processed table is cached at
  `stdpath("cache")/vide-autocomplete/members.json`; the first completion in a
  `luau`/`lua` buffer builds it automatically.

## How it works

- `lua/vide/data.lua` — downloads the API dump, resolves member inheritance, and
  caches a slim `class → members` table.
- `lua/vide/context.lua` — scrubs strings/comments and detects whether the cursor
  is in a `create` class-name string or at a property-key slot.
- `lua/vide/source.lua` — the blink source that turns the above into completion
  items.

## Credits

Inspired by the [Vide Autocomplete](https://marketplace.visualstudio.com/items?itemName=GigaHD.vide-autocomplete)
VSCode extension; this is an independent Neovim implementation.
