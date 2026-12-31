-- Run from the repository root with nvim-dap on the runtime path:
-- nvim --clean --cmd 'set rtp^=/path/to/nvim-dap' -l test/set_upvalue.lua
if ... == "target" then
  local count = 1
  local function increment()
    count = count + 1 -- breakpoint
  end
  increment()
  _G.result = count
  return
end

local dap = require("dap")
local file = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")
local child = vim.fn.jobstart({ vim.v.progpath, "--clean", "--headless", "--embed" }, { rpc = true })
local function target(code, ...)
  return vim.rpcrequest(child, "nvim_exec_lua", code, { ... })
end

local function test()
  local server = target([[
    vim.opt.runtimepath:prepend(vim.fn.getcwd())
    return require("osv").launch({ break_on_exception = false })
  ]])
  dap.adapters.nlua = { type = "server", host = server.host, port = server.port }
  vim.cmd.edit(vim.fn.fnameescape(file))
  vim.fn.search("-- breakpoint$")
  dap.toggle_breakpoint()
  dap.run({ name = "upvalue", type = "nlua", request = "attach" })
  assert(vim.wait(5000, function() return target('return require("osv").is_attached()') end), "attach timed out")
  vim.rpcnotify(child, "nvim_exec_lua", 'assert(loadfile(...))("target")', { file })
  assert(vim.wait(5000, function()
    local session = dap.session()
    return session and session.current_frame and session.current_frame.scopes ~= nil
  end), "breakpoint timed out")
  local session = dap.session()
  local scope = session.current_frame.scopes[1]
  local response
  session:request("setVariable", {
    variablesReference = scope.variablesReference,
    name = "count",
    value = "41",
  }, function(err, body)
    assert(not err, vim.inspect(err))
    response = body
  end)
  assert(vim.wait(5000, function() return response ~= nil end), "no setVariable response")
  dap.continue()
  assert(vim.wait(5000, function() return target("return result") ~= vim.NIL end), "resume timed out")
  assert(target("return result") == 42, "upvalue was not updated")
  assert(response.value == "41", vim.inspect(response))
end

local ok, err = pcall(test)
vim.fn.jobstop(child)
assert(ok, err)
print("setVariable updated the captured value")
