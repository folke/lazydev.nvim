local Config = require("lazydev.config")
local Lsp = require("lazydev.lsp")
local Pkg = require("lazydev.pkg")
local Util = require("lazydev.util")
local Workspace = require("lazydev.workspace")

local M = {}

---@type table<number,number>
M.attached = {}

---@type table<string, vim.loader.ModuleInfo|false>
M.modules = {}

function M.setup()
  for _, lib in ipairs(Config.libs) do
    if #lib.words == 0 and #lib.mods == 0 and #lib.files == 0 then
      Workspace.global():add(lib.path)
    end
  end

  -- debounce updates in the same tick
  local update = vim.schedule_wrap(M.update)
  local timer = assert(vim.uv.new_timer())
  M.update = function()
    timer:start(0, 0, update)
  end

  local group = vim.api.nvim_create_augroup("lazydev", { clear = true })

  vim.api.nvim_create_autocmd("LspAttach", {
    group = group,
    callback = function(ev)
      local client = vim.lsp.get_client_by_id(ev.data.client_id)
      if client and Lsp.supports(client) then
        M.on_attach(client, ev.buf)
      end
    end,
  })

  -- Attach to all existing clients
  for _, client in ipairs(M.get_clients()) do
    for buf in pairs(client.attached_buffers) do
      M.on_attach(client, buf)
    end
  end

  -- Check for library changes
  M.update()
end

--- Gets all supported Lua language server clients
---@return vim.lsp.Client[]
function M.get_clients()
  local ret = Util.get_clients()
  return vim.tbl_filter(function(client)
    return Lsp.supports(client)
  end, ret)
end

--- Attach to the buffer
---@param client vim.lsp.Client
function M.on_attach(client, buf)
  local root = Workspace.get_root(client, vim.api.nvim_buf_get_name(buf))
  local ws = Workspace.get(client, root)
  if not ws:enabled() then
    return
  end
  Lsp.attach(client)
  if not M.attached[buf] then
    M.attached[buf] = buf
    vim.api.nvim_buf_attach(buf, false, {
      on_lines = function(_, b, _, first, _, last)
        M.on_lines(b, first, last)
      end,
      on_detach = function()
        M.attached[buf] = nil
      end,
      on_reload = function()
        M.on_lines(buf, 0, vim.api.nvim_buf_line_count(buf))
      end,
    })
  end
  -- Scan for this client even when another server is already attached.
  M.on_lines(buf, 0, vim.api.nvim_buf_line_count(buf), { ws })
  M.on_file(buf, ws)
  M.update()
end

--- Triggered when lines are changed
---@param buf number
---@param first number
---@param last number
---@param workspaces? lazydev.Workspace[]
function M.on_lines(buf, first, last, workspaces)
  workspaces = workspaces or Workspace.for_buf(buf)
  if #workspaces == 0 then
    return
  end
  local lines = vim.api.nvim_buf_get_lines(buf, first, last, false)
  for _, line in ipairs(lines) do
    M.on_line(workspaces, line)
  end
end

---@param workspaces lazydev.Workspace[]
---@param line string
function M.on_line(workspaces, line)
  -- Check for words
  for word, paths in pairs(Config.words) do
    if line:find(word) then
      for _, ws in ipairs(workspaces) do
        ws:add(paths)
      end
    end
  end
  -- Check for modules
  local module = Pkg.get_module(line)
  if module then
    for _, ws in ipairs(workspaces) do
      M.on_mod(ws, module)
    end
  end
end

--- Check if a module is available and add it to the library
---@param ws lazydev.Workspace
---@param modname string
function M.on_mod(ws, modname)
  -- Check for configured modules. An addon for a different server is not an override.
  local paths = Config.mods[modname]
    and vim.tbl_filter(function(path)
      return ws:accepts(path)
    end, Config.mods[modname])
  if paths and #paths > 0 then
    return ws:add(paths)
  end

  -- Check for modules in Neovim plugins
  local key = ws.root .. "\0" .. modname
  local mod = M.modules[key]

  if mod == nil then
    -- resolve module in order:
    -- * workspace root
    -- * loaded plugins
    -- * unloaded plugins
    mod = vim.loader.find(modname, { rtp = false, paths = { ws.root } })[1]
      or vim.loader.find(modname)[1]
      or vim.loader.find(modname, { rtp = false, paths = Pkg.get_unloaded(modname) })[1]
      or false
    M.modules[key] = mod
  end

  if mod then
    local lua = mod.modpath:find("/lua/", 1, true)
    local path = lua and mod.modpath:sub(1, lua - 1) or mod.modpath
    if path then
      ws:add(path)
    end
  else
    local modpath = Pkg.find_rock(modname)
    if modpath then
      ws:add(modpath)
    end
  end
end

---@param buf number
---@param ws lazydev.Workspace
function M.on_file(buf, ws)
  -- Check for words
  for file, paths in pairs(Config.files) do
    if file == vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":p:t") then
      ws:add(paths)
    end
  end
end

--- Update language server settings with the current library
function M.update()
  if package.loaded["neodev"] then
    vim.notify_once(
      "Please disable `neodev.nvim` in your config.\nThis is no longer needed when you use `lazydev.nvim`",
      vim.log.levels.WARN
    )
  end
  for _, client in ipairs(M.get_clients()) do
    local update = false

    for _, root in ipairs(Workspace.get_roots(client)) do
      if Workspace.get(client, root):update() then
        update = true
      end
    end

    if update then
      Lsp.attach(client)
      Lsp.update(client)
    end
  end
end

return M
