#!/usr/bin/env Rscript
# Post-render SEO pass for the English edition.
#
# Quarto emits neither a canonical link nor hreflang alternates, and this book
# is a page-for-page translation of tidy_finance_vn_vi (identical file names), so
# without hreflang the two editions compete with each other in search instead of
# being served to the right audience. Run automatically via the
# `project: post-render:` key in _quarto.yml, and safe to re-run by hand:
#   Rscript post-render-seo.R
#
# It also points the sitemap's home page entry at the canonical root URL
# (Quarto lists it as .../index.html, which the canonical link does not name).

SELF  <- "https://mikenguyen13.github.io/tidy_finance_vn/"
OTHER <- "https://mikenguyen13.github.io/tidy_finance_vn_vi/"
SELF_LANG  <- "en"
OTHER_LANG <- "vi"
XDEFAULT   <- SELF # English edition is the default for unmatched locales
OUT <- "docs"

# Pages with no counterpart in the Vietnamese edition yet. They get a canonical
# link but no hreflang pair, which would otherwise point at a missing page.
# Remove a file from this list once the Vietnamese edition publishes it.
ONLY_HERE <- c(
  "40_ml_earnings_forecasts.html",
  "58_deposit_franchise_branching.html",
  "59_esg_driven_flows.html",
  "65_interest_deduction_caps.html",
  "66_reaction_tests.html"
)

page_url <- function(base, file) {
  if (identical(file, "index.html")) base else paste0(base, file)
}

files <- list.files(OUT, pattern = "\\.html$", full.names = TRUE)
changed <- 0L

for (f in files) {
  html <- paste(readLines(f, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  if (!grepl("</head>", html, fixed = TRUE)) next

  file <- basename(f)
  self_url  <- page_url(SELF, file)
  other_url <- page_url(OTHER, file)

  # Only pair pages that actually exist in both editions.
  tags <- sprintf('<link rel="canonical" href="%s">', self_url)
  if (!(file %in% ONLY_HERE)) {
    tags <- c(
      tags,
      sprintf('<link rel="alternate" hreflang="%s" href="%s">', SELF_LANG, self_url),
      sprintf('<link rel="alternate" hreflang="%s" href="%s">', OTHER_LANG, other_url),
      sprintf('<link rel="alternate" hreflang="x-default" href="%s">',
              page_url(XDEFAULT, file))
    )
  }
  block <- paste0(paste(tags, collapse = "\n"), "\n")

  # Idempotent: strip any block we wrote before, then re-insert.
  html <- gsub('<link rel="canonical"[^>]*>\n?', "", html)
  html <- gsub('<link rel="alternate" hreflang="[^"]*"[^>]*>\n?', "", html)
  html <- sub("</head>", paste0(block, "</head>"), html, fixed = TRUE)

  writeLines(html, f, useBytes = TRUE)
  changed <- changed + 1L
}

cat(sprintf("post-render-seo: canonical + hreflang written to %d pages\n", changed))

# Sitemap: list the home page under its canonical URL.
sitemap <- file.path(OUT, "sitemap.xml")
if (file.exists(sitemap)) {
  xml <- paste(readLines(sitemap, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  xml <- gsub(sprintf("<loc>%sindex.html</loc>", SELF), sprintf("<loc>%s</loc>", SELF),
              xml, fixed = TRUE)
  writeLines(xml, sitemap, useBytes = TRUE)
  cat("post-render-seo: sitemap home page entry set to the canonical URL\n")
}
