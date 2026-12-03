-- Appends the end-of-page boxes to every HTML page of the book (one filter,
-- no per-chapter edits). Registered under `filters:` in _quarto.yml; the PDF
-- is left untouched. In page order:
--
--   * "Related in other books": up to three chapters of the author's other
--     books that match this one (includes/related-books.json), plus this
--     chapter in the Vietnamese edition. Plain URLs, never UTM tags: links
--     between the book sites are counted as referrals by host.
--   * "Cite this section": APA and BibTeX for the chapter (the book on the home
--     page), from the book's entry in research-methods-mcp/sources.yml.
--   * "Use this book with your AI assistant": the Research Methods Library MCP
--     endpoint tagged ?src=book-tidy-finance-vn, a copy button, Cursor and
--     VS Code install buttons, and collapsed steps for the other assistants.
--
-- The boxes sit at the very end of the page so they never push chapter content
-- down on phones. Styles are in styles.css (.book-endmatter).

local SITE = "https://mikenguyen13.github.io/tidy_finance_vn/"
local BOOK_TITLE = "Applying Tidy Finance with Python to Vietnam"
local BOOK_KEY = "Nguyen2026TidyFinanceVN"
local AUTHOR_APA = "Nguyen, M."
local AUTHOR_BIB = "Nguyen, Mike"
local YEAR = "2026"

local VI_SITE = "https://mikenguyen13.github.io/tidy_finance_vn_vi/"
local VI_TITLE = "Tài Chính Ứng Dụng với Python"
-- Chapters the Vietnamese edition has not published yet (keep in step with
-- ONLY_HERE in post-render-seo.R).
local VI_MISSING = { ["40_ml_earnings_forecasts"] = true }

local SRC_ID = "book-tidy-finance-vn"
local ENDPOINT = "https://research-methods-mcp.vercel.app/mcp?src=" .. SRC_ID
local SERVER_SITE = "https://research-methods-mcp.vercel.app/"
-- Install links in the format of the research-methods-mcp README, with this
-- book's tagged endpoint: Cursor takes base64 JSON, VS Code URL-encoded JSON.
local CURSOR_INSTALL = "https://cursor.com/en/install-mcp?name=research-methods&config="
  .. "eyJ1cmwiOiJodHRwczovL3Jlc2VhcmNoLW1ldGhvZHMtbWNwLnZlcmNlbC5hcHAvbWNwP3NyYz1ib29rLXRpZHktZmluYW5jZS12biJ9"
local VSCODE_INSTALL = "https://insiders.vscode.dev/redirect/mcp/install?name=research-methods&config="
  .. "%7B%22type%22%3A%22http%22%2C%22url%22%3A%22https%3A%2F%2Fresearch-methods-mcp.vercel.app"
  .. "%2Fmcp%3Fsrc%3Dbook-tidy-finance-vn%22%7D"

-- Pages that get no end matter.
local SKIP = { references = true }

local function page_stem()
  local path = quarto.doc.input_file or ""
  local name = path:match("([^/\\]+)$") or path
  return (name:gsub("%.qmd$", ""))
end

local function page_url(base, stem)
  if stem == "index" then return base end
  return base .. stem .. ".html"
end

local function esc(s)
  return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function bib_esc(s)
  return (s:gsub("([&%%#_])", "\\%1"))
end

-- Chapter title: the YAML title if there is one, else the first level-1 heading,
-- without the chapter number Quarto puts in front ("16&nbsp; The Capital ...").
local function strip_number(s)
  s = s:gsub("^[%d%.]+\xC2\xA0%s*", "")
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function chapter_title(doc)
  if doc.meta.title then return strip_number(pandoc.utils.stringify(doc.meta.title)) end
  for _, b in ipairs(doc.blocks) do
    if b.t == "Header" and b.level == 1 then return strip_number(pandoc.utils.stringify(b.content)) end
  end
  return nil
end

local related_cache
local function related_for(stem)
  if related_cache == nil then
    related_cache = {}
    local dir = pandoc.path.directory(PANDOC_SCRIPT_FILE)
    local fh = io.open(pandoc.path.join({ dir, "related-books.json" }), "r")
    if fh then
      related_cache = quarto.json.decode(fh:read("a"))
      fh:close()
    end
  end
  return related_cache[stem] or {}
end

local function related_box(stem)
  local items = {}
  for i, r in ipairs(related_for(stem)) do
    if i > 3 then break end
    table.insert(items, '<li><a href="' .. esc(r.url) .. '">' .. esc(r.title) .. '</a>, <em>'
      .. esc(r.book) .. '</em></li>')
  end
  local vi = nil
  if not VI_MISSING[stem] then
    local label = stem == "index" and "Vietnamese edition" or "This chapter in Vietnamese"
    vi = '<p class="book-related-vi">' .. label .. ': <a href="' .. page_url(VI_SITE, stem)
      .. '" hreflang="vi"><span lang="vi">' .. VI_TITLE .. '</span></a></p>'
  end
  if #items == 0 and vi == nil then return nil end
  local out = { '<div class="book-related" role="navigation" aria-label="Related in other books">',
    '<p class="book-endmatter-title">Related in other books</p>' }
  if #items > 0 then table.insert(out, '<ul>' .. table.concat(items) .. '</ul>') end
  if vi then table.insert(out, vi) end
  table.insert(out, '</div>')
  return table.concat(out, "\n")
end

local function cite_box(stem, title)
  local url = page_url(SITE, stem)
  local heading, apa, bib
  if stem == "index" or title == nil then
    heading = "Cite this book"
    apa = AUTHOR_APA .. " (" .. YEAR .. "). <em>" .. esc(BOOK_TITLE) .. "</em>. "
      .. '<a href="' .. SITE .. '">' .. SITE .. '</a>'
    bib = "@book{" .. BOOK_KEY .. ",\n"
      .. "  author = {" .. AUTHOR_BIB .. "},\n"
      .. "  title  = {" .. bib_esc(BOOK_TITLE) .. "},\n"
      .. "  year   = {" .. YEAR .. "},\n"
      .. "  url    = {" .. SITE .. "}\n}"
  else
    heading = "Cite this section"
    local key = BOOK_KEY .. "_" .. (stem:gsub("^%d+_", ""))
    apa = AUTHOR_APA .. " (" .. YEAR .. "). " .. esc(title) .. ". In <em>" .. esc(BOOK_TITLE)
      .. "</em>. " .. '<a href="' .. url .. '">' .. url .. '</a>'
    bib = "@inbook{" .. key .. ",\n"
      .. "  author  = {" .. AUTHOR_BIB .. "},\n"
      .. "  title   = {" .. bib_esc(BOOK_TITLE) .. "},\n"
      .. "  chapter = {" .. bib_esc(title) .. "},\n"
      .. "  year    = {" .. YEAR .. "},\n"
      .. "  url     = {" .. url .. "}\n}"
  end
  return table.concat({
    '<div class="book-cite" role="region" aria-label="' .. heading .. '">',
    '<p class="book-endmatter-title">' .. heading .. '</p>',
    '<p class="book-cite-apa">' .. apa .. '</p>',
    '<details><summary>BibTeX</summary><pre class="book-cite-bibtex">' .. esc(bib) .. '</pre></details>',
    '</div>',
  }, "\n")
end

local function ai_box()
  return table.concat({
    '<div class="book-ai-box" role="complementary" aria-label="Use this book with your AI assistant">',
    '<p class="book-endmatter-title">Use this book with your AI assistant</p>',
    '<p>Ask questions about this book in Claude, ChatGPT, Gemini, Copilot, Cursor, or any assistant that supports MCP, with answers that cite the section.</p>',
    '<p class="book-ai-endpoint"><code>' .. ENDPOINT .. '</code> '
      .. '<button type="button" class="book-ai-copy" data-copy="' .. ENDPOINT .. '">Copy</button></p>',
    '<p class="book-ai-install">'
      .. '<a href="' .. CURSOR_INSTALL .. '"><img src="https://cursor.com/deeplink/mcp-install-dark.svg" alt="Add to Cursor" height="24" loading="lazy"></a> '
      .. '<a href="' .. VSCODE_INSTALL .. '"><img src="https://img.shields.io/badge/VS_Code-Install_server-0098FF?logo=visualstudiocode&amp;logoColor=white" alt="Install in VS Code" height="24" loading="lazy"></a></p>',
    -- Steps for the other assistants, collapsed so the box stays small.
    '<details class="book-ai-more"><summary>Set up in Claude, ChatGPT, Gemini, and others</summary>',
    '<ul>',
    '<li><strong>Claude</strong> (web, desktop, mobile): Settings → Connectors → Add custom connector; paste the address above.</li>',
    '<li><strong>ChatGPT</strong> (web, paid plans): Settings → Apps → Advanced: turn on developer mode, then create a connector with the address above and no authentication.</li>',
    '<li><strong>Gemini</strong> (gemini.google.com): Settings → Connectors → Custom; paste the address above.</li>',
    '<li><strong>Le Chat, Perplexity, Copilot Studio</strong>: add a custom MCP connector with the address above and no authentication.</li>',
    '<li><strong>Claude Code</strong>: <code>claude mcp add --transport http research-methods &quot;' .. ENDPOINT .. '&quot;</code></li>',
    '<li><strong>Gemini CLI</strong>: <code>gemini mcp add --transport http research-methods &quot;' .. ENDPOINT .. '&quot;</code></li>',
    '<li><strong>Codex</strong>: <code>codex mcp add research-methods --url &quot;' .. ENDPOINT .. '&quot;</code></li>',
    '</ul>',
    '<p><a href="' .. SERVER_SITE .. '?src=' .. SRC_ID .. '#setup">Windsurf, Zed, and every other assistant</a></p>',
    '</details>',
    '</div>',
    '<script>',
    'document.addEventListener("click", function (e) {',
    '  var b = e.target.closest && e.target.closest(".book-ai-copy");',
    '  if (!b || !navigator.clipboard) return;',
    '  navigator.clipboard.writeText(b.getAttribute("data-copy")).then(function () {',
    '    b.textContent = "Copied";',
    '    setTimeout(function () { b.textContent = "Copy"; }, 1500);',
    '  });',
    '});',
    '</script>',
  }, "\n")
end

function Pandoc(doc)
  if not quarto.doc.is_format("html") then return nil end
  local stem = page_stem()
  if SKIP[stem] then return nil end

  local parts = {}
  local related = related_box(stem)
  if related then table.insert(parts, related) end
  table.insert(parts, cite_box(stem, chapter_title(doc)))
  table.insert(parts, ai_box())

  doc.blocks:insert(pandoc.RawBlock("html",
    '<div class="book-endmatter">\n' .. table.concat(parts, "\n") .. '\n</div>'))
  return doc
end
