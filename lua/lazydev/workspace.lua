local Config = require("lazydev.config")
local Pkg = require("lazydev.pkg")
local Util = require("lazydev.util")

local have_0_12 = vim.fn.has("nvim-0.12") == 1

---@class lazydev.Workspace
---@field root string
---@field client_id number
---@field settings? table
---@field library string[]
local M = {}
M.__index = M
M.SINGLE = "single"
M.GLOBAL = "global"

---@type table<string,lazydev.Workspace>
M.workspaces = {}

function M.is_special(root)
  return root == M.SINGLE or root == M.GLOBAL
end

---@param client_id number
---@param root string
function M.new(client_id, root)
  local self = setmetatable({
    root = root,
    client_id = client_id,
    library = {},
  }, M)
  if not M.is_special(root) then
    self:add(root)
  end
  return self
end

---@param client vim.lsp.Client|number
---@param root string
function M.get(client, root)
  root = M.is_special(root) and root or Util.norm(root)
  local client_id = type(client) == "number" and client or client.id
  local id = client_id .. root
  if not M.workspaces[id] then
    M.workspaces[id] = M.new(client_id, root)
  end
  return M.workspaces[id]
end

function M.global()
  return M.get(-1, M.GLOBAL)
end

---@param client vim.lsp.Client
function M.single(client)
  return M.get(client, M.SINGLE)
end

---@param buf number
---@return lazydev.Workspace[]
function M.for_buf(buf)
  local Lsp = require("lazydev.lsp")
  local path = vim.api.nvim_buf_get_name(buf)
  local ret = {}
  for _, client in ipairs(Util.get_clients({ bufnr = buf })) do
    if Lsp.supports(client) then
      local ws = M.get(client, M.get_root(client, path))
      if ws:enabled() then
        ret[#ret + 1] = ws
      end
    end
  end
  return ret
end

---@param opts {buf?:number, path?:string, client_name?:string}
function M.find(opts)
  if opts.buf then
    return M.for_buf(opts.buf)[1]
  elseif opts.path then
    for _, ws in pairs(M.workspaces) do
      local client = ws:client()
      if client and (not opts.client_name or client.name == opts.client_name) and not M.is_special(ws.root) then
        if ws:has(opts.path) then
          return ws
        end
      end
    end
  end
end

--- Returns the effective root directory of the workspace.
--- If a client is already attached, then return its non-normalized root_dir,
--- if it matches the workspace root.
function M:root_dir()
  local client = self:client()
  if client and client.root_dir and Util.norm(client.root_dir) == self.root then
    return client.root_dir
  end
  return self.root
end

---@param path string
---@param opts? {library?:boolean}
function M:has(path, opts)
  opts = opts or {}
  path = Util.norm(path)
  local dirs = { self.root } ---@type string[]
  if opts.library ~= false then
    vim.list_extend(dirs, self.library)
    vim.list_extend(dirs, M.global().library)
  end
  for _, dir in ipairs(dirs) do
    if (path .. "/"):sub(1, #dir + 1) == dir .. "/" then
      return true
    end
  end
end

---@param client vim.lsp.Client
---@return string[]
function M.get_roots(client)
  local roots = vim.tbl_map(function(folder)
    return Util.uri_to_fname(folder.uri) or folder.name
  end, client.workspace_folders or {})
  return #roots > 0 and roots or { client.root_dir or M.SINGLE }
end

---@param client vim.lsp.Client
---@param path? string
function M.get_root(client, path)
  local roots = M.get_roots(client)
  local best ---@type string?
  if path and path ~= "" then
    path = Util.norm(path)
    for _, root in ipairs(roots) do
      local dir = Util.norm(root)
      local prefix = dir:gsub("/$", "") .. "/"
      if (path == dir or path:sub(1, #prefix) == prefix) and (not best or #root > #best) then
        best = root
      end
    end
  end
  return best or roots[1]
end

---@param client vim.lsp.Client
function M.config_section(client)
  return client.name == "emmylua_ls" and "emmylua" or "Lua"
end

---@param path string
function M:accepts(path)
  local addon = Util.lua_ls_addon(path)
  if not addon then
    return true
  end
  if addon == "luv/library" and have_0_12 then
    return false
  end
  local client = self:client()
  return self.root == M.GLOBAL or (client and client.name == "lua_ls")
end

---@param path string|string[]
function M:add(path)
  if type(path) == "table" then
    for _, p in ipairs(path) do
      self:add(p)
    end
    return
  end
  ---@cast path string
  if M.is_special(path) or not self:accepts(path) then
    return
  end
  local addon = Util.lua_ls_addon(path)
  if addon then
    -- Keep it symbolic until sending settings to LuaLS, which expands ${3rd} itself.
    path = "${lua_ls}" .. (addon == "" and "" or "/" .. addon)
  else
    path = Util.norm(path)
    local client = self:client()
    -- EmmyLua already indexes the project as source, not a library.
    if path == self.root and client and client.name == "emmylua_ls" then
      return
    end

    -- try to resolve to a plugin path
    if not Util.is_absolute(path) and not vim.uv.fs_stat(path) then
      local name, extra = path:match("([^/]+)(/?.*)")
      if name then
        local pp = Pkg.get_plugin_path(name)
        path = pp and (pp .. extra) or path
      end
    end

    path = Util.norm(vim.uv.fs_realpath(path) or path)
    -- append /lua if it exists
    if Config.lua_root and not path:find("/lua/?$") and vim.uv.fs_stat(path .. "/lua") then
      path = path .. "/lua"
    end
  end
  if path ~= self.root and not vim.tbl_contains(self.library, path) then
    table.insert(self.library, path)
    if self.root ~= M.GLOBAL then
      vim.schedule(function()
        require("lazydev.buf").update()
      end)
    end
  end
end

function M:client()
  return vim.lsp.get_client_by_id(self.client_id)
end

function M:enabled()
  return self.root == M.GLOBAL or Config.is_enabled(self.root)
end

---@param client vim.lsp.Client
function M:get_settings(client)
  local settings = vim.deepcopy(client.settings or {})
  local section = M.config_section(client)
  local config = settings[section] or {}
  if section == "Lua" then
    config = vim.tbl_deep_extend("force", config, {
      runtime = {
        version = "LuaJIT",
        path = Config.lua_root and { "?.lua", "?/init.lua" } or { "lua/?.lua", "lua/?/init.lua" },
        pathStrict = true,
      },
      workspace = {
        checkThirdParty = false,
        ignoreDir = Config.lua_root and { "/lua" } or nil,
      },
    })
  elseif
      M.is_special(self.root)
      or not (
        vim.uv.fs_stat(self.root .. "/.emmyrc.json")
        or vim.uv.fs_stat(self.root .. "/.emmyrc.lua")
        or vim.uv.fs_stat(self.root .. "/.luarc.json")
      )
  then
    -- Don't let our LuaJIT default override a project config.
    if config["runtime.version"] == nil then
      config.runtime = vim.tbl_extend("keep", config.runtime or {}, { version = "LuaJIT" })
    end
  end
  settings[section] = config
  config.workspace = config.workspace or {}
  local library = config.workspace.library or {}
  if section == "emmylua" and config["workspace.library"] ~= nil then
    library = config["workspace.library"]
    config["workspace.library"] = nil
  end
  config.workspace.library = library
  local seen = {} ---@type table<string,boolean>
  for _, entry in ipairs(library) do
    local path = type(entry) == "table" and entry.path or entry
    if type(path) == "string" then
      seen[path] = true
    end
  end
  for _, paths in ipairs({ M.global().library, self.library }) do
    for _, path in ipairs(paths) do
      local addon = Util.lua_ls_addon(path)
      if not addon or section == "Lua" then
        path = addon and path:gsub("^%${lua_ls}", "${3rd}") or path
        if not seen[path] then
          seen[path] = true
          table.insert(library, path)
        end
      end
    end
  end
  return settings
end

function M:update()
  local client = self:client()
  if not client or not self:enabled() then
    return
  end
  local settings = self:get_settings(client)
  if not vim.deep_equal(settings, self.settings) then
    self.settings = settings
    if Config.debug then
      self:debug()
    end
    return true
  end
end

---@param opts? {details: boolean}
function M:debug(opts)
  local client = self:client()
  local section = client and M.config_section(client)
  local rc = section == "Lua"
      and not M.is_special(self.root)
      and vim.fs.find(".luarc.json", { upward = true, path = self.root })[1]
  if rc then
    Util.warn("Found `.luarc.json` in workspace. This may break **lazydev.nvim**\n- `" .. rc .. "`")
  end
  opts = opts or {}
  local root = M.is_special(self.root) and "[" .. self.root .. "]" or vim.fn.fnamemodify(self.root, ":~")
  local lines = { "## " .. root .. (client and (" (" .. client.name .. ")") or "") }
  local library = section and vim.tbl_get(self.settings or {}, section, "workspace", "library") or {}
  for _, entry in ipairs(library) do
    local path = type(entry) == "table" and entry.path or entry
    if type(path) == "string" then
      local addon = Util.lua_ls_addon(path)
      path = addon and path:gsub("^%${3rd}", "${lua_ls}") or vim.fn.fnamemodify(path, ":~")
      local plugin = Pkg.get_plugin_name(path .. "/")
      table.insert(lines, "- " .. (plugin and "**" .. plugin .. "** " or "") .. ("`" .. path .. "`"))
    end
  end
  if opts.details then
    lines[#lines + 1] = "```lua"
    lines[#lines + 1] = "settings = " .. vim.inspect(self.settings)
    lines[#lines + 1] = "```"
  end
  Util.info(lines)
end

return M
