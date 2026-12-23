-- MCP の中身。AI にできるのは、話した言葉をジャーナルに入れることと、自分が入れた言葉を直すことだけ。
-- 読む・消す・目次や結論を書く道具は、わざと用意しない
local doc = require('almalog.doc')

local M = {}

local INSTRUCTIONS = [[
almalog は、本人が自分の言葉で書くジャーナルです。あなたの役目は、本人が話した（音声入力した）言葉を、そのまま今日のジャーナルに入れることだけです。

- 言葉は変えない。要約しない、言い換えない、きれいな文章に直さない。言いよどみや迷いも、考えの一部なので残す。
- してよいのは、改行と句読点を整えることと、明らかな聞き取りの間違い（同音の誤変換など）を直すことだけ。
- 改行は、一文か短いまとまりごとに入れる。考えが変わる所には空行を入れる。
- 話題が変わったら topics の要素を分ける。間に区切り（---）が自動で入る。細かく分けすぎない。
- 直前に入れた話の続きなら continue を true にする。区切りは入らない。
- 聞き取りが怪しい言葉は、推測で決めずに本人に聞く。
- あなたの返事・感想・まとめ・見出しは、絶対に入れない。
- 「ジャーナルに入れて」「書いて」と言われた時、または本人がジャーナルとして話している時だけ入れる。
- 直す（fix_journal）のは、本人に「ここを直して」と言われた時だけ。
- 入れた後は、入った文章をそのまま見せる。それ以上の感想は、聞かれない限り言わない。
]]

local TOOLS = {
  {
    name = 'add_journal',
    title = 'ジャーナルに入れる',
    description = '本人が話した言葉を、今日のジャーナルの一番下に足す。言葉は変えない（改行・句読点・明らかな誤変換だけ整える）。話題ごとに topics を分けると、間に --- が入る。AI の返事・要約・見出しは入れない。',
    inputSchema = {
      type = 'object',
      properties = {
        topics = { type = 'array', minItems = 1, items = { type = 'string' }, description = '話した言葉。話題ごとに1つ。話題が1つなら要素も1つ' },
        continue = { type = 'boolean', description = '直前の話の続きなら true（最初の --- を入れない）' },
      },
      required = { 'topics' },
      additionalProperties = false,
    },
    annotations = { readOnlyHint = false, destructiveHint = false, idempotentHint = false, openWorldHint = false },
  },
  {
    name = 'fix_journal',
    title = '入れた言葉を直す',
    description = '本人に頼まれた時だけ使う。add_journal で入れた文章の中の言葉を1か所、置き換える。本人が手で書いた文章や、後から書き換えた行は直せない。書き足すことには使えない。',
    inputSchema = {
      type = 'object',
      properties = {
        old = { type = 'string', description = '間違っている言葉。1行の中の、そのままの文字' },
        new = { type = 'string', description = '正しい言葉' },
      },
      required = { 'old', 'new' },
      additionalProperties = false,
    },
    annotations = { readOnlyHint = false, destructiveHint = false, idempotentHint = false, openWorldHint = false },
  },
}

local function read(path)
  local f = io.open(path, 'r')
  if not f then return end
  local s = f:read('*a')
  f:close()
  return vim.split((s:gsub('\n$', '')), '\n', { plain = true })
end

local function write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  local real = vim.uv.fs_realpath(path) or path
  local tmp = real .. '.tmp' .. vim.uv.os_getpid()
  local f = assert(io.open(tmp, 'w'))
  assert(f:write(text))
  assert(f:close())
  assert(vim.uv.fs_rename(tmp, real))
end

--- opts = { dir = ジャーナルの置き場, state = 入れた文章の控え（json）, today = 関数 }
function M.new(opts)
  local self = {}
  local function file(name) return opts.dir .. '/' .. name .. '.md' end
  local function log()
    local l = read(opts.state)
    local ok, t = pcall(vim.json.decode, table.concat(l or {}, '\n'))
    return ok and type(t) == 'table' and t or {}
  end
  local function save_log(t)
    while #t > 300 do table.remove(t, 1) end
    write(opts.state, vim.json.encode(t))
  end

  --- 一つの話題の文章を、行の並びにする。だめなら nil, 理由
  local function clean(text)
    local lines = vim.split((text:gsub('\r\n?', '\n')), '\n', { plain = true })
    for i, l in ipairs(lines) do
      lines[i] = l:gsub('%s+$', '')
      if l:match('^%s*%-%-%-+%s*$') then return nil, '--- は書けません。話題が変わる所で topics を分けてください' end
      if l:match('^#+%s') then return nil, '見出しは付けられません。話した言葉だけを入れてください' end
      if l:find('<a id=', 1, true) then return nil, '<a id= は使えません' end
    end
    while lines[1] == '' do table.remove(lines, 1) end
    while lines[#lines] == '' do lines[#lines] = nil end
    if #lines == 0 then return nil, '文章が空です' end
    return lines
  end

  function self.add_journal(a)
    local topics = type(a.topics) == 'string' and { a.topics } or a.topics
    if type(topics) ~= 'table' or #topics == 0 then return nil, 'topics が要ります' end
    local parts = {}
    for _, t in ipairs(topics) do
      if type(t) ~= 'string' then return nil, 'topics は文字の並びにしてください' end
      local l, why = clean(t)
      if not l then return nil, why end
      parts[#parts + 1] = l
    end
    local name = opts.today()
    local lines = read(file(name))
    if not lines then
      lines = { doc.JOURNAL, '' }
    elseif not vim.tbl_contains(lines, doc.JOURNAL) then
      return nil, name .. '.md に「' .. doc.JOURNAL .. '」がありません'
    end
    -- 今ある行には触らず、後ろに足すだけにする（画面で書いている途中でも合わせられるように）
    local empty = true
    for i = #lines, 1, -1 do
      if lines[i] == doc.JOURNAL then break end
      if lines[i]:match('%S') and not doc.is_mark(lines[i]) then empty = false break end
    end
    local added = {}
    if lines[#lines]:match('%S') then added[1] = '' end
    for i, p in ipairs(parts) do
      if i > 1 or not (empty or a.continue) then vim.list_extend(added, i > 1 and { '', '---', '' } or { '---', '' }) end
      vim.list_extend(added, p)
    end
    vim.list_extend(lines, added)
    write(file(name), table.concat(lines, '\n') .. '\n')
    local t = log()
    for _, p in ipairs(parts) do t[#t + 1] = { file = name, lines = p } end
    save_log(t)
    while added[1] == '' do table.remove(added, 1) end
    return name .. ' に入れました。\n\n' .. table.concat(added, '\n')
  end

  function self.fix_journal(a)
    local old, new = a.old, a.new
    if type(old) ~= 'string' or type(new) ~= 'string' or old == '' then return nil, 'old と new が要ります' end
    if (old .. new):find('\n') then return nil, '直せるのは1行の中の言葉だけです' end
    if not new:match('%S') then return nil, '消すことはできません。本人が almalog で消してください' end
    local n = vim.fn.strchars
    if n(old) > 100 then return nil, 'old が長すぎます。間違っている言葉だけを指定してください' end
    if n(new) > n(old) * 2 + 10 then return nil, '元より長くなりすぎます。書き足すことには使えません' end
    if new:match('^#+%s') or new:find('<a id=', 1, true) then return nil, '見出しや目印は書けません' end
    local t, hits = log(), {}
    local files = {}
    for _, e in ipairs(t) do
      files[e.file] = files[e.file] or read(file(e.file)) or {}
      for i, l in ipairs(e.lines) do
        if l:find(old, 1, true) then
          local where = {}
          for j, x in ipairs(files[e.file]) do if x == l then where[#where + 1] = j end end
          if #where == 1 then hits[#hits + 1] = { e = e, i = i, line = l, at = where[1] } end
          if #where > 1 then return nil, '同じ行が' .. #where .. 'か所にあり、どれか決められません。本人が almalog で直してください' end
        end
      end
    end
    if #hits == 0 then return nil, '「' .. old .. '」は、入れた文章の中に見つかりません（本人が書いた文章と、後から書き換えた行は直せません）' end
    if #hits > 1 then return nil, '「' .. old .. '」が' .. #hits .. 'か所あります。前後の言葉も含めて、どれか分かるように指定してください' end
    local h = hits[1]
    local s, e = h.line:find(old, 1, true)
    if h.line:find(old, e + 1, true) then return nil, '同じ行に「' .. old .. '」が2回あります。前後の言葉も含めて指定してください' end
    local fixed = h.line:sub(1, s - 1) .. new .. h.line:sub(e + 1)
    if fixed:match('^%s*%-%-%-+%s*$') or fixed:match('^#+%s') then return nil, '区切りや見出しにはできません' end
    local lines = files[h.e.file]
    lines[h.at] = fixed
    write(file(h.e.file), table.concat(lines, '\n') .. '\n')
    h.e.lines[h.i] = fixed
    save_log(t)
    return ('%s を直しました。\n\n前: %s\n後: %s'):format(h.e.file, h.line, fixed)
  end

  --- JSON-RPC の1件。返事が要らなければ nil
  function self.rpc(m)
    if type(m) ~= 'table' or type(m.method) ~= 'string' then
      return { jsonrpc = '2.0', id = type(m) == 'table' and m.id or vim.NIL, error = { code = -32600, message = 'invalid request' } }
    end
    if m.id == nil then return end
    local function ok(r) return { jsonrpc = '2.0', id = m.id, result = r } end
    if m.method == 'initialize' then
      return ok({
        protocolVersion = m.params and m.params.protocolVersion or '2025-06-18',
        capabilities = { tools = vim.empty_dict() },
        serverInfo = { name = 'almalog', version = '1' },
        instructions = INSTRUCTIONS,
      })
    elseif m.method == 'ping' then
      return ok(vim.empty_dict())
    elseif m.method == 'tools/list' then
      return ok({ tools = TOOLS })
    elseif m.method == 'tools/call' then
      local p = m.params or {}
      if p.name ~= 'add_journal' and p.name ~= 'fix_journal' then
        return { jsonrpc = '2.0', id = m.id, error = { code = -32602, message = 'unknown tool' } }
      end
      local good, text, why = pcall(self[p.name], type(p.arguments) == 'table' and p.arguments or {})
      if not good then text, why = nil, '書き込めませんでした: ' .. tostring(text) end
      return ok({ content = { { type = 'text', text = text or why } }, isError = text == nil })
    end
    return { jsonrpc = '2.0', id = m.id, error = { code = -32601, message = 'method not found' } }
  end

  return self
end

return M
