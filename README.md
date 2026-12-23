# 💻 `lazydev.nvim`

**lazydev.nvim** configures [LuaLS](https://luals.github.io/) (`lua_ls`) and
[EmmyLua Analyzer](https://github.com/EmmyLuaLs/emmylua-analyzer-rust) (`emmylua_ls`)
for editing your **Neovim** config by lazily updating your workspace libraries.

## ✨ Features

- much faster auto-completion, since only the modules you `require`
  in open Neovim files will be loaded.
- no longer needed to configure what plugin sources you want
  to have enabled for a certain project
- load third-party type definitions, including libraries from [LuaCATS](https://github.com/LuaCATS)
- will update your workspace libraries for:
  - **require** statements: `require("nvim-treesitter")`
  - **LazyDev comments**: `-- lazydev: nvim-treesitter`
  - **module annotations**: `---@module "nvim-treesitter"`
- [nvim-cmp](https://github.com/hrsh7th/nvim-cmp), [blink.cmp](https://github.com/Saghen/blink.cmp) and [nvim_coq](https://github.com/ms-jpq/coq_nvim) completion source for the above

![2024-06-01_21-02-40](https://github.com/folke/lazydev.nvim/assets/292349/c5f23225-88eb-454d-9b4e-1bf9183f7ff8)

## ⚠️ Limitations

- If you have files that only use types from a plugin,
  then those types won't be available in your workspace.
- completion for module names when typing `require(...)`
  will only return loaded modules in your workspace.
- To get around the above, you can:
  - pre-load those plugins with the `library` option.
  - use the **nvim-cmp**, **blink.cmp** or **coq_nvim** completion source to get all available modules.
- Neovim types are **NOT** included and also no longer needed
  on **Neovim >= 0.10**

## ⚡️ Requirements

- Neovim >= 0.10.0
- [lazy.nvim](https://github.com/folke/lazy.nvim) plugin manager
  - **OR** a plugin manager that uses **Neovim**'s native package system

## 📦 Installation

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
return {
  {
    "folke/lazydev.nvim",
    ft = "lua", -- only load on lua files
    opts = {
      library = {
        -- See the configuration section for more details
        -- Load LuaLS's bundled luv types when `vim.uv` is found (Neovim < 0.12).
        { path = "${lua_ls}/luv/library", words = { "vim%.uv" } },
        -- Load nvim-lspconfig's generated types for `lspconfig.settings.*` annotations.
        { path = "nvim-lspconfig/lua/lspconfig/types/lsp", words = { "lspconfig%.settings%." } },
      },
    },
  },
  { -- optional cmp completion source for require statements and module annotations
    "hrsh7th/nvim-cmp",
    opts = function(_, opts)
      opts.sources = opts.sources or {}
      table.insert(opts.sources, {
        name = "lazydev",
        group_index = 0, -- set group index to 0 to skip loading LSP completions
      })
    end,
  },
  { -- optional blink completion source for require statements and module annotations
    "saghen/blink.cmp",
    opts = {
      sources = {
        -- add lazydev to your completion providers
        default = { "lazydev", "lsp", "path", "snippets", "buffer" },
        providers = {
          lazydev = {
            name = "LazyDev",
            module = "lazydev.integrations.blink",
            -- make lazydev completions top priority (see `:h blink.cmp`)
            score_offset = 100,
          },
        },
      },
    },
  }
  -- { "folke/neodev.nvim", enabled = false }, -- make sure to uninstall or disable neodev.nvim
}
```

## ⚙️ Configuration

> [!TIP]
> You can force enable/disable **lazydev** in certain project folders using [:h 'exrc'](https://neovim.io/doc/user/options.html#'exrc')
> with `vim.g.lazydev_enabled = true` or `vim.g.lazydev_enabled = false`

Use `${lua_ls}/…` for libraries bundled with LuaLS. `${3rd}/…` still works as
an alias. LazyDev ignores both prefixes for `emmylua_ls` and skips the bundled
`luv/library` on Neovim 0.12+, which ships its own `vim.uv` types. For EmmyLua,
use regular paths to external stubs; it does not bundle these addons.

Examples:

```lua

{
  "folke/lazydev.nvim",
  ft = "lua", -- only load on lua files
  opts = {
    library = {
      -- Library paths can be absolute
      "~/projects/my-awesome-lib",
      -- Or relative, which means they will be resolved from the plugin dir.
      "lazy.nvim",
      -- It can also be a table with trigger words / mods
      -- Load LuaLS's bundled luv types when `vim.uv` is found (Neovim < 0.12).
      { path = "${lua_ls}/luv/library", words = { "vim%.uv" } },
      -- always load the LazyVim library
      "LazyVim",
      -- Only load the lazyvim library when the `LazyVim` global is found
      { path = "LazyVim", words = { "LazyVim" } },
      -- Load the wezterm types when the `wezterm` module is required
      -- Needs `DrKJeff16/wezterm-types` to be installed
      { path = "wezterm-types", mods = { "wezterm" } },
      -- Load the xmake types when opening file named `xmake.lua`
      -- Needs `LelouchHe/xmake-luals-addon` to be installed
      { path = "xmake-luals-addon/library", files = { "xmake.lua" } },
    },
    -- always enable unless `vim.g.lazydev_enabled = false`
    -- This is the default
    enabled = function(root_dir)
      return vim.g.lazydev_enabled == nil and true or vim.g.lazydev_enabled
    end,
    -- disable when a .luarc.json file is found
    enabled = function(root_dir)
      return not vim.uv.fs_stat(root_dir .. "/.luarc.json")
    end,
  },
},
```

To add Busted and luassert types with either language server, install the LuaCATS
stubs with lazy.nvim and let LazyDev add them when it finds `describe` or `assert`:

```lua
return {
  { "LuaCATS/busted", lazy = true },
  { "LuaCATS/luassert", lazy = true },
  {
    "folke/lazydev.nvim",
    opts = function(_, opts)
      opts.library = opts.library or {}
      vim.list_extend(opts.library, {
        { path = "luassert/library", words = { "assert" } },
        { path = "busted/library", words = { "describe" } },
      })
    end,
  },
}
```

Use `-- lazydev: module.name` to add a library without a runtime `require`
or a language-server annotation. Quotes are optional, and extra dashes and
whitespace are accepted. LazyDev resolves a **module name**, not a plugin name.
For stubs that aren’t discoverable as Lua modules, map the name with `mods`,
for example `{ path = "luassert/library", mods = { "luassert" } }`.

Default settings:

```lua
---@alias lazydev.Library {path:string, words:string[], mods:string[]}
---@alias lazydev.Library.spec string|{path:string, words?:string[], mods?:string[]}
---@class lazydev.Config
local defaults = {
  runtime = vim.env.VIMRUNTIME --[[@as string]],
  library = {}, ---@type lazydev.Library.spec[]
  integrations = {
    -- Reuse the workspace for LuaLS and EmmyLua library files.
    -- Only create a new workspace if the buffer is not part
    -- of an existing workspace or one of its libraries
    lspconfig = true,
    -- add the cmp source for completion of:
    -- `require "modname"`
    -- `---@module "modname"`
    cmp = true,
    -- same, but for Coq
    coq = false,
  },
  ---@type boolean|(fun(root:string):boolean?)
  enabled = function(root_dir)
      return vim.g.lazydev_enabled == nil and true or vim.g.lazydev_enabled
  end,
}
```

## 🚀 Usage

Install and enable either `lua_ls` or `emmylua_ls` and start editing Lua files.
LazyDev sets the workspace libraries for the attached server; no manual
`workspace.library` configuration is needed for LazyDev's libraries.

If you don't use [nvim-lspconfig](https://github.com/neovim/nvim-lspconfig),
then you can use `require('lazydev').find_workspace(buf?)` to check if the buffer
is part of an existing workspace or its libraries.

The `:LazyDev` command:

- `:LazyDev` or `:LazyDev debug` will show a notification with the **lazydev**
  settings for the current buffer.
- `:LazyDev lsp`: will show a notification with the settings for
  **any** attached LSP servers.
