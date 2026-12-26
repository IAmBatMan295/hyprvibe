"$schema" = "https://raw.githubusercontent.com/JanDeDobbeleer/oh-my-posh/main/themes/schema.json"
version = 4
final_space = true
console_title_template = '{{ .Shell }} in {{ .Folder }}'

[[blocks]]
type = 'prompt'
alignment = 'left'
newline = true

  # PATH BLOCK: solid lighter_background surface, no brackets
  [[blocks.segments]]
  type = 'path'
  style = 'plain'
  foreground = '{{ bright_foreground }}'
  background = '{{ lighter_background }}'
  template = ' {{ .Path }} '

  [blocks.segments.options]
  style = 'full'

  # GIT BLOCK: 55% alpha blend of path surface over terminal background (softer than path, never blends into bg)
  [[blocks.segments]]
  type = 'git'
  style = 'plain'
  foreground = '{{ muted }}'
  background = '{{ prompt_git_bg }}'
  template = ' {{ .HEAD }}{{ if or (.Working.Changed) (.Staging.Changed) }}<{{ accent }}>*</>{{ end }}{{ if or (gt .Behind 0) (gt .Ahead 0) }} {{ if gt .Behind 0 }}⇣{{ end }}{{ if gt .Ahead 0 }}⇡{{ end }}{{ end }} '

  [blocks.segments.options]
  branch_icon = ''
  fetch_status = true
