-- Run from the repository root: nvim --headless -u NONE -l tests/lsp.lua
vim.opt.rtp:prepend(vim.fn.getcwd())

local Pkg = require("lazydev.pkg")
assert(Pkg.get_module("-- lazydev: luassert") == "luassert")
assert(Pkg.get_module([[  --- lazydev : "luassert"  ]]) == "luassert")
assert(Pkg.get_module("\t----lazydev:'foo-bar/baz'") == "foo-bar.baz")
assert(Pkg.get_module("---@module 'luassert'") == "luassert")
assert(Pkg.get_module([[require("luassert")]]) == "luassert")
assert(Pkg.get_module([[-- lazydev: require("luassert")]]) == "luassert")
assert(not Pkg.get_module("- lazydev: luassert"))
assert(not Pkg.get_module("-- lazydev: 'luassert\""))
assert(not Pkg.get_module("-- lazydev:"))
assert(not Pkg.get_module([[local text = "-- lazydev: luassert"]]))
assert(Pkg.get_module("-- lazydev: ", { before = true }) == "")
assert(Pkg.get_module([[-- lazydev: "lua]], { before = true }) == "lua")
local name, forward_slash = Pkg.get_module("-- lazydev: foo/bar", { before = true })
assert(name == "foo.bar" and forward_slash)

local tmp = vim.fn.tempname()
local root = tmp .. "/project with spaces"
local early = tmp .. "/early"
local later = tmp .. "/later"
local configured = { path = early, ignoreGlobs = { "**/test.lua" } }
vim.fn.mkdir(root .. "/lua", "p")
vim.fn.mkdir(early, "p")
vim.fn.mkdir(later, "p")

local buf = vim.api.nvim_get_current_buf()
local uri_from_fname = vim.uri and vim.uri.from_fname or vim.uri_from_fname
local notifications = {}
local function notify(name, params)
  assert(name == "workspace/didChangeConfiguration")
  table.insert(notifications, params)
end
local function mock_client(id, name, settings, rooted)
  return {
    id = id,
    name = name,
    settings = settings,
    workspace_folders = rooted and { { uri = uri_from_fname(root), name = "Project" } } or nil,
    attached_buffers = { [buf] = true },
    notify = vim.fn.has("nvim-0.11") == 1 and function(_, ...)
      notify(...)
    end or notify,
  }
end
local lua_ls = mock_client(1, "lua_ls", { Lua = { hint = { enable = true } } }, true)
local emmy = mock_client(2, "emmylua_ls", {
  emmylua = {
    hint = { enable = true },
    codeLens = { enable = false },
    runtime = { version = "LuaJIT3", requirePattern = { "?/init.lua" } },
    workspace = { library = { configured } },
  },
}, true)
local single = mock_client(3, "emmylua_ls", {}, false)
local clients = { lua_ls, emmy }
local get_clients = vim.lsp.get_clients
local get_client_by_id = vim.lsp.get_client_by_id
vim.lsp.get_clients = function()
  return clients
end
vim.lsp.get_client_by_id = function(id)
  return ({ lua_ls, emmy, single })[id]
end

vim.api.nvim_buf_set_name(buf, root .. "/lua/options.lua")
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "ADD_EARLY" })
require("lazydev").setup({
  integrations = { lspconfig = false, cmp = false },
  library = {
    "${lua_ls}/busted/library",
    "${3rd}/busted/library",
    "${lua_ls}/luv/library",
    { path = "${3rd}/luv/library", words = { "ADD_EARLY" } },
    { path = "${3rd}/luassert/library", words = { "ADD_EARLY" } },
    { path = early, words = { "ADD_EARLY" } },
    { path = later, mods = { "test.later" } },
  },
})

local Lsp = require("lazydev.lsp")
local function request(client, items)
  return Lsp.on_workspace_configuration(nil, { items = items }, { client_id = client.id })
end
local function config(client, section, path)
  return request(client, { { section = section, scopeUri = path and uri_from_fname(path) } })[1]
end
local function count(list, value)
  local n = 0
  for _, item in ipairs(list) do
    n = n + (item == value and 1 or 0)
  end
  return n
end

assert(
  vim.wait(1000, function()
    return #notifications == 2
  end),
  "expected a configuration notification for each client"
)
assert(lua_ls.handlers["workspace/configuration"] and emmy.handlers["workspace/configuration"])
assert(type(notifications[1].settings.Lua) == "table")
assert(notifications[2].settings == vim.NIL)
local lua = config(lua_ls, "Lua", root)
local emmy_config = config(emmy, "emmylua", root)
assert(lua.hint.enable and lua.runtime.pathStrict and not lua.workspace.checkThirdParty)
assert(emmy_config.hint.enable and not emmy_config.codeLens.enable)
assert(emmy_config.runtime.version == "LuaJIT3" and emmy_config.runtime.requirePattern[1] == "?/init.lua")
assert(emmy_config.runtime.pathStrict == nil and emmy_config.workspace.ignoreDir == nil)
assert(config(emmy, "Lua", root) == vim.NIL)
assert(config(single, "emmylua").runtime.version == "LuaJIT")
assert(config(lua_ls, "Lua").workspace == nil)
assert(vim.deep_equal(request(emmy, { { section = "missing" }, { section = "emmylua.codeLens.enable" } }), {
  vim.NIL,
  false,
}))
assert(vim.deep_equal(emmy_config.workspace.library[1], configured))
assert(#emmy.settings.emmylua.workspace.library == 1)
assert(not vim.tbl_contains(emmy_config.workspace.library, early), "don't duplicate a structured entry")
for _, path in ipairs(emmy_config.workspace.library) do
  assert(type(path) ~= "string" or not path:find("${", 1, true), "LuaLS addon leaked into EmmyLua")
end
assert(vim.tbl_contains(lua.workspace.library, early))
assert(count(lua.workspace.library, "${3rd}/busted/library") == 1)
assert(count(lua.workspace.library, "${3rd}/luassert/library") == 1)
assert(count(lua.workspace.library, "${3rd}/luv/library") == (vim.fn.has("nvim-0.12") == 1 and 0 or 1))

vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "  --- lazydev : 'test.later'  " })
assert(
  vim.wait(1000, function()
    return #notifications == 4
  end),
  "expected a reload after discovering another library"
)
assert(vim.tbl_contains(config(lua_ls, "Lua.workspace.library", root), later))
assert(vim.tbl_contains(config(emmy, "emmylua.workspace.library", root .. "/lua/options.lua"), later))

vim.fn.writefile({ '{ "runtime": { "version": "Lua5.4" } }' }, root .. "/.emmyrc.json")
emmy.settings.emmylua.runtime = nil
assert(config(emmy, "emmylua", root).runtime == nil, "don't override an EmmyLua project config")

vim.g.lazydev_enabled = false
assert(vim.deep_equal(config(emmy, "emmylua", root), emmy.settings.emmylua))
vim.lsp.get_clients = get_clients
vim.lsp.get_client_by_id = get_client_by_id
vim.fn.delete(tmp, "rf")
print("LazyDev LSP tests passed")
