require("git"):setup { order = 1500 }
require("full-border"):setup { type = ui.Border.ROUNDED }

require("relative-motions"):setup {
  show_numbers = "relative_absolute",
  show_motion  = true,
}

require("bookmarks"):setup {
  last_directory = { enable = true, persist = false },
  persist        = "all",
  desc_format    = "full",
  file_pick_mode = "hover",
  notify         = { enable = true, timeout = 1 },
}

local catppuccin = require("yatline-catppuccin"):setup("mocha")
require("yatline"):setup { theme = catppuccin }
