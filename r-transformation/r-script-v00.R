# Run once if these packages are not already installed:
#install.packages(c("openxlsx", "readxl"))

format_dates <- function(x) {
  x <- trimws(gsub(" \\[[A-Za-z]\\]", "", x, perl = TRUE))
  x <- sub(" \\(provisional\\)$", "", x, ignore.case = TRUE)
  unrecognised <- character()

  formatted <- vapply(x, function(label) {
    if (is.na(label) || !nzchar(label)) {
      unrecognised <<- c(unrecognised, "<missing date>")
      return(label)
    }

    monthly <- regmatches(label, regexec(
      "^([A-Za-z]+) ([0-9]{4})$", label
    ))[[1]]
    if (length(monthly) &&
        tolower(monthly[2]) %in% tolower(c(month.name, month.abb, "Sept"))) {
      return(label)
    }

    parts <- regmatches(label, regexec(
      "^([A-Za-z]+)(?: ([0-9]{4}))? to ([A-Za-z]+)(?: \\(Q[1-4]\\))? ([0-9]{4})$",
      label, perl = TRUE
    ))[[1]]

    if (length(parts)) {
      months <- match(
        tolower(substr(parts[c(2, 4)], 1, 3)),
        tolower(month.abb)
      )
      end_year <- as.integer(parts[5])
      start_year <- if (nzchar(parts[3])) as.integer(parts[3]) else end_year

      if (!anyNA(months) &&
          start_year * 12 + months[1] <= end_year * 12 + months[2]) {
        if (start_year == end_year &&
            months[1] %in% c(1L, 4L, 7L, 10L) &&
            months[2] == months[1] + 2L) {
          return(sprintf("Q%d %d", (months[1] - 1L) %/% 3L + 1L, end_year))
        }

        if (months[1] == 1L && months[2] == 12L) {
          if (start_year == end_year) return(as.character(end_year))
          return(sprintf("%d to %d", start_year, end_year))
        }

        next_month <- as.Date(sprintf(
          "%04d-%02d-01",
          end_year + as.integer(months[2] == 12L),
          months[2] %% 12L + 1L
        ))
        last_day <- as.integer(format(next_month - 1, "%d"))
        return(sprintf(
          "1 %s %d to %d %s %d",
          month.name[months[1]], start_year,
          last_day, month.name[months[2]], end_year
        ))
      }
    } else if (grepl(
      paste0(
        "^(Q[1-4] [0-9]{4}|[0-9]{4}( to [0-9]{4})?|",
        "[0-9]{1,2} [A-Za-z]+ [0-9]{4}|",
        "[0-9]{1,2}( [A-Za-z]+( [0-9]{4})?)? to ",
        "[0-9]{1,2} [A-Za-z]+ [0-9]{4}|",
        "[0-9]{1,2}/[0-9]{1,2}/[0-9]{4})$"
      ),
      label
    )) {
      return(label)
    }

    unrecognised <<- c(unrecognised, label)
    label
  }, character(1), USE.NAMES = FALSE)

  if (length(unrecognised)) {
    warning(
      paste(c("Unrecognised date labels (left unchanged):", unique(unrecognised)),
            collapse = "\n"),
      call. = FALSE
    )
  }

  formatted
}

extract_first_tables <- function(path) {
  
  wb <- openxlsx::loadWorkbook(path)
  
  # Select numbered measure tabs, preserving workbook order.
  sheets <- readxl::excel_sheets(path)
  sheets <- sheets[grepl("^[0-9]+\\.[0-9]+_", sheets)]
  
  if (length(sheets) == 0L) {
    stop("No numbered measure tabs were found.")
  }
  
  results <- list()
  issues <- character()
  
  for (sheet in sheets) {
    
    # Get the defined Excel tables and their cell ranges.
    tables <- openxlsx::getTables(wb, sheet = sheet)
    ranges <- attr(tables, "refs")
    
    if (length(tables) == 0L ||
        length(ranges) != length(tables)) {
      issues <- c(issues, paste(sheet, "- no usable table definitions"))
      next
    }
    
    # Find the topmost table by its starting row.
    clean_ranges <- gsub("\\$", "", ranges)
    first_cells <- sub(":.*$", "", clean_ranges)
    start_rows <- as.integer(gsub("[^0-9]", "", first_cells))
    
    if (anyNA(start_rows)) {
      issues <- c(issues, paste(sheet, "- could not identify table position"))
      next
    }
    
    first_table <- which.min(start_rows)
    
    # Read as text initially to preserve period labels and markers.
    dat <- readxl::read_excel(
      path,
      sheet = sheet,
      range = ranges[first_table],
      col_names = TRUE,
      col_types = "text",
      trim_ws = FALSE,
      .name_repair = "minimal"
    )
    
    if (ncol(dat) < 2L) {
      issues <- c(issues, paste(sheet, "- first table has fewer than two columns"))
      next
    }
    
    headings <- toupper(trimws(names(dat)))
    
    has_lci <- ncol(dat) >= 3L &&
      grepl("LCI", headings[3], fixed = TRUE)
    
    has_uci <- ncol(dat) >= 4L &&
      grepl("UCI", headings[4], fixed = TRUE)
    
    results[[sheet]] <- data.frame(
      date = dat[[1]],
      num_uk = dat[[2]],
      ci_lower = if (has_lci) dat[[3]] else rep(NA_character_, nrow(dat)),
      ci_upper = if (has_uci) dat[[4]] else rep(NA_character_, nrow(dat)),
      # Retain the full tab name as an unambiguous measure identifier.
      series_id = rep(sheet, nrow(dat)),
      stringsAsFactors = FALSE,
      check.names = FALSE
    )
  }
  
  if (length(issues)) {
    warning(
      paste(c("Tabs requiring review:", issues), collapse = "\n"),
      call. = FALSE
    )
  }
  
  if (length(results) == 0L) {
    stop("No tables could be extracted.")
  }
  
  combined <- do.call(rbind, unname(results))
  rownames(combined) <- NULL
  
  # Keep formatted values as text so CSV output retains one decimal place.
  format_values <- function(x) {
    x <- gsub(" \\[[A-Za-z]\\]", "", x, perl = TRUE)
    parsed <- suppressWarnings(as.numeric(x))
    numeric_values <- !is.na(parsed)
    x[numeric_values] <- sprintf("%.1f", parsed[numeric_values])
    x
  }
  
  for (column in c("num_uk", "ci_lower", "ci_upper")) {
    combined[[column]] <- format_values(combined[[column]])
  }
  
  combined$date <- format_dates(combined$date)
  
  combined
}

# Extract into an R data frame.
wellbeing <- extract_first_tables("ukmeasuresofnationalwellbeingjune2026.xlsx")

# Inspect the result.
head(wellbeing)
str(wellbeing)

# Optional: save a separate CSV file.
write.csv(wellbeing, "wellbeing_extracted.csv", row.names = FALSE, na = "")
