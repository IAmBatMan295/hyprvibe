@define-color window_bg_color {{ background }};
@define-color window_fg_color {{ foreground }};
@define-color view_bg_color {{ background }};
@define-color view_fg_color {{ foreground }};
@define-color popover_bg_color {{ dark_background }};
@define-color popover_fg_color {{ foreground }};
@define-color accent_color {{ accent }};
@define-color accent_bg_color {{ accent }};
@define-color accent_fg_color {{ on_accent }};
@define-color headerbar_bg_color {{ dark_background }};
@define-color headerbar_fg_color {{ foreground }};
@define-color borders {{ lighter_background }};
@define-color popup_border_color alpha({{ muted }}, 0.72);

/* Standard Selection Tokens */
@define-color theme_selected_bg_color {{ selection }};
@define-color theme_selected_fg_color {{ bright_foreground }};

/* Extended Libadwaita / GTK Semantic Tokens */
@define-color sidebar_bg_color {{ dark_background }};
@define-color sidebar_fg_color {{ foreground }};
@define-color card_bg_color {{ lighter_background }};
@define-color card_fg_color {{ foreground }};
@define-color dialog_bg_color {{ dark_background }};
@define-color dialog_fg_color {{ foreground }};
@define-color destructive_color {{ red }};
@define-color destructive_bg_color {{ red }};
@define-color destructive_fg_color {{ background }};
@define-color success_color {{ green }};
@define-color success_bg_color {{ green }};
@define-color success_fg_color {{ background }};
@define-color warning_color {{ yellow }};
@define-color warning_bg_color {{ yellow }};
@define-color warning_fg_color {{ background }};

/* Selection Highlight */
selection {
    background-color: {{ selection }};
    color: {{ bright_foreground }};
}

/* Common Controls & Inputs */
button {
    background-color: {{ lighter_background }};
    color: {{ foreground }};
}
button:hover {
    border-color: {{ accent }};
}
button:checked,
button:active {
    background-color: {{ selection }};
    border: 1px solid {{ accent }};
    color: {{ bright_foreground }};
}

/* Override adw-gtk3 stripping left/right borders on dialog & message-dialog buttons */
dialog .dialog-action-area button,
messagedialog .dialog-action-area button,
messagedialog.csd .dialog-action-area button,
.dialog-action-area button {
    border-style: solid;
    border-width: 1px;
    border-color: alpha({{ muted }}, 0.65);
}
dialog .dialog-action-area button:hover,
messagedialog .dialog-action-area button:hover,
messagedialog.csd .dialog-action-area button:hover,
.dialog-action-area button:hover {
    border-color: {{ accent }};
}

/* Crisp thin borders on right-click menus, menubar popups, submenus & tooltips
   (overrides adw-gtk3's `.csd menu { border: none; }`) */
menu,
.menu,
.context-menu,
.csd menu,
.csd .menu,
.csd .context-menu,
tooltip,
tooltip.background {
    background-color: {{ dark_background }};
    border: 1px solid @popup_border_color;
    box-shadow: none;
}

menu separator,
.menu separator,
.context-menu separator {
    background-color: alpha({{ muted }}, 0.34);
    min-height: 1px;
    margin: 4px 0;
}

entry,
spinbutton {
    background-color: {{ dark_background }};
    color: {{ foreground }};
    border-color: {{ lighter_background }};
}
entry:focus,
entry:focus-within,
spinbutton:focus-within {
    border-color: {{ accent }};
    outline-color: {{ accent }};
}

/* Sidebar, Places, TreeView, ListView & Menu Highlights */
treeview.view:selected,
treeview.view:selected:focus,
treeview.view:selected:backdrop,
treeview:selected,
treeview:selected:focus,
treeview:selected:backdrop,
row:selected,
row:selected:focus,
row:selected:backdrop,
placessidebar row:selected,
placessidebar row:selected:focus,
placessidebar row:selected:backdrop,
.shortcuts-pane treeview:selected,
.shortcuts-pane treeview:selected:focus,
.shortcuts-pane treeview:selected:backdrop {
    background-color: {{ selection }};
    color: {{ bright_foreground }};
}

treeview.view:hover:not(:selected),
row:hover:not(:selected),
placessidebar row:hover:not(:selected),
modelbutton:hover,
menuitem:hover {
    background-color: {{ lighter_background }};
}

/* Keep Thunar/GTK sidebar rows (Places, Devices, Network) sharp & edge-to-edge */
.shortcuts-pane treeview,
.shortcuts-pane treeview:selected,
.shortcuts-pane treeview:hover,
treeview.view,
treeview.view:selected,
treeview.view:hover,
placessidebar row,
placessidebar row:selected,
placessidebar row:hover {
    border-radius: 0;
}

/* Scrollbar Track & Handle */
scrollbar slider {
    background-color: alpha({{ muted }}, 0.55);
}
scrollbar slider:hover,
scrollbar slider:active {
    background-color: {{ accent }};
}

/* Switches, Sliders & Progress Bars */
switch:checked {
    background-color: {{ accent }};
    border-color: {{ accent }};
    color: {{ on_accent }};
}
switch:checked > slider,
switch:checked slider {
    background-color: {{ on_accent }};
    border: 1px solid {{ accent }};
}

scale highlight,
scale > trough > highlight,
progressbar progress,
progressbar > trough > progress {
    background-color: {{ accent }};
    border-color: {{ accent }};
}

scale slider,
scale > trough > slider {
    background-image: none;
    background-color: {{ foreground }};
    border: 2px solid {{ accent }};
    box-shadow: none;
}
scale slider:hover,
scale > trough > slider:hover {
    background-color: {{ bright_foreground }};
    border-color: {{ accent }};
}
scale slider:active,
scale > trough > slider:active {
    background-color: {{ accent }};
    border-color: {{ accent }};
}

/* Notebook Active Tab Indicator */
notebook > header.top > tabs > tab:checked {
    box-shadow: inset 0 -3px {{ accent }};
    color: {{ bright_foreground }};
}
notebook > header.bottom > tabs > tab:checked {
    box-shadow: inset 0 3px {{ accent }};
    color: {{ bright_foreground }};
}
notebook > header.left > tabs > tab:checked {
    box-shadow: inset -3px 0 {{ accent }};
    color: {{ bright_foreground }};
}
notebook > header.right > tabs > tab:checked {
    box-shadow: inset 3px 0 {{ accent }};
    color: {{ bright_foreground }};
}
notebook > header tab:checked {
    color: {{ bright_foreground }};
}

/* Checkboxes and Radios */
check:checked,
checkbutton:checked check {
    background-color: {{ accent }};
    border-color: {{ accent }};
    color: {{ on_accent }};
}
radio:checked,
radiobutton:checked radio {
    background-color: {{ accent }};
    border-color: {{ accent }};
    color: {{ on_accent }};
}
