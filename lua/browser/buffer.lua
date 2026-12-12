local M = {}

local buf_counter = 0

---@param title string
---@return string
local function make_buf_name(title)
  buf_counter = buf_counter + 1
  local name = (title or "browser"):gsub('[/\\:*?"<>|%c]', "_"):sub(1, 80)
  return string.format("browser://%d/%s", buf_counter, name)
end

---@return string|nil
local function get_url_under_cursor()
  local line = vim.api.nvim_get_current_line()
  local col = vim.api.nvim_win_get_cursor(0)[2] + 1

  -- Markdown links
  local bufnr = vim.api.nvim_get_current_buf()
  local ok, node = pcall(vim.treesitter.get_node, {
    bufnr = bufnr,
    ignore_injections = false,
  })

  if ok then
    while node do
      if node:type() == "inline_link" then
        for child in node:iter_children() do
          if child:type() == "link_destination" then
            return vim.treesitter.get_node_text(child, bufnr)
          end
        end
      elseif node:type() == "uri_autolink" then
        return vim.treesitter.get_node_text(node, bufnr)
      end

      node = node:parent()
    end
  end

  -- Bare URL: http(s)://...
  local url_pat = "https?://[%w%.%-%_/%%%?%=%&#%+%:@%[%]%(%)%!%~%*%'%,%;]+"
  start = 1
  while true do
    local s, e, url = line:find("(" .. url_pat .. ")", start)
    if not s then
      break
    end
    if col >= s and col <= e then
      return url
    end
    start = e + 1
  end

  return nil
end

---@param page BrowserPage
---@param fetch_config table
---@param split_cmd string|nil  e.g. "split", "vsplit", nil for current window
---@return number bufnr
function M.open(page, fetch_config, split_cmd)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(bufnr, make_buf_name(page.title))

  local content = (page.content or ""):gsub("\\n", "\n"):gsub("\r\n", "\n"):gsub("\r", "\n")
  content = content:gsub("([^\n])%s*(##+ )", "%1\n%2")
  content = content:gsub("([%.%?%!])%s+(# %u)", "%1\n%2")
  content = content:gsub("([%.%)])%s+%* ", "%1\n* ")
  local lines = vim.split(content, "\n", { plain = true })
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)

  vim.bo[bufnr].filetype = "markdown"
  vim.bo[bufnr].buftype = "nofile"
  vim.bo[bufnr].modifiable = false
  vim.bo[bufnr].swapfile = false

  vim.b[bufnr].browser_url = page.url
  vim.b[bufnr].browser_title = page.title

  if split_cmd then
    vim.cmd(split_cmd)
  end
  vim.api.nvim_win_set_buf(0, bufnr)

  M.setup_keymaps(bufnr, fetch_config)

  return bufnr
end

---@param bufnr number
---@param fetch_config table
function M.setup_keymaps(bufnr, fetch_config)
  local function follow_link(split_cmd)
    local url = get_url_under_cursor()
    if not url then
      vim.notify("No link under cursor", vim.log.levels.INFO)
      return
    end

    vim.notify("Fetching " .. url .. "...", vim.log.levels.INFO)
    require("browser.fetch").fetch(url, fetch_config, function(page, err)
      if err then
        vim.notify("browser.nvim: " .. err, vim.log.levels.ERROR)
        return
      end
      M.open(page, fetch_config, split_cmd or "split")
    end)
  end

  vim.keymap.set("n", "<CR>", function()
    follow_link("split")
  end, { buffer = bufnr, desc = "Follow link (split)" })

  vim.keymap.set("n", "gf", function()
    follow_link("vsplit")
  end, { buffer = bufnr, desc = "Follow link (vsplit)" })
end

return M
