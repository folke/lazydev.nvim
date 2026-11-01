local Util = require("lazydev.util")
local Workspace = require("lazydev.workspace")

---@diagnostic disable-next-line:deprecated
local uri_to_fname = (vim.uri and vim.uri.to_fname) and vim.uri.to_fname or vim.uri_to_fname

local M = {}
M.attached = {} ---@type table<number,boolean>
M.supported_clients = { "lua_ls", "emmylua_ls" }

---@param client? vim.lsp.Client
function M.supports(client)
  return client and vim.tbl_contains(M.supported_clients, client.name)
end

---@param client vim.lsp.Client
function M.attach(client)
  if M.attached[client.id] then
    return
  end

  M.attached[client.id] = true

  -- lspconfig can share a handlers table between clients.
  client.handlers = vim.tbl_extend("force", {}, client.handlers or {}, {
    ["workspace/configuration"] = M.on_workspace_configuration,
  })
end

---@param params lsp.ConfigurationParams
function M.on_workspace_configuration(_, params, ctx)
  local client = vim.lsp.get_client_by_id(ctx.client_id)
  if not client or not params.items then
    return {}
  end

  local response = {}
  local section = Workspace.config_section(client)
  for _, item in ipairs(params.items) do
    local settings = client.settings or vim.empty_dict()
    local name = item.section
    local keys = name and vim.split(name, ".", { plain = true })
    if not name or name == "" or keys[1] == section then
      local path = item.scopeUri and item.scopeUri:match("^file:") and Util.uri_to_fname(item.scopeUri) or nil
      local root = Workspace.get_root(client, path)
      -- LuaLS also asks for unscoped settings for files outside its workspaces.
      -- Keep the LazyDev configuration scoped to the workspace in that case.
      if item.scopeUri or section ~= "Lua" or root == Workspace.SINGLE then
        local ws = Workspace.get(client, root)
        if ws:enabled() then
          settings = ws:get_settings(client)
        end
      end
    end
    local value = keys and vim.tbl_get(settings, unpack(keys))
    if value == nil and (not name or name == "") then
      value = settings
    end
    table.insert(response, value == nil and vim.NIL or value)
  end
  return response
end

---@param client vim.lsp.Client
function M.update(client)
  local params = { settings = client.name == "lua_ls" and { Lua = vim.empty_dict() } or vim.NIL }
  if vim.fn.has("nvim-0.11") == 1 then
    client:notify("workspace/didChangeConfiguration", params)
  else
    client.notify("workspace/didChangeConfiguration", params)
  end
end

return M
