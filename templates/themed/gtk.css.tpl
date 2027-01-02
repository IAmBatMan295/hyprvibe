@define-color window_bg_color {{ surface }};
@define-color window_fg_color {{ foreground }};
@define-color view_bg_color {{ surface }};
@define-color view_fg_color {{ foreground }};
@define-color popover_bg_color {{ surface_sunken }};
@define-color popover_fg_color {{ foreground }};
@define-color accent_color {{ accent }};
@define-color accent_bg_color {{ accent }};
@define-color accent_fg_color {{ on_accent }};
@define-color headerbar_bg_color {{ surface_sunken }};
@define-color headerbar_fg_color {{ title }};
@define-color borders {{ border }};
@define-color popup_border_color {{ border }};

/* Standard Selection Tokens */
@define-color theme_selected_bg_color {{ selection }};
@define-color theme_selected_fg_color {{ on_selection }};

/* Extended Libadwaita / GTK Semantic Tokens */
@define-color sidebar_bg_color {{ surface_sunken }};
@define-color sidebar_fg_color {{ foreground }};
@define-color card_bg_color {{ surface_raised }};
@define-color card_fg_color {{ foreground }};
@define-color dialog_bg_color {{ surface_sunken }};
@define-color dialog_fg_color {{ foreground }};
@define-color destructive_color {{ error }};
@define-color destructive_bg_color {{ error }};
@define-color destructive_fg_color {{ on_error }};
@define-color success_color {{ success }};
@define-color success_bg_color {{ success }};
@define-color success_fg_color {{ on_success }};
@define-color warning_color {{ warning }};
@define-color warning_bg_color {{ warning }};
@define-color warning_fg_color {{ on_warning }};

/* Selection Highlight */
selection {
    background-color: {{ selection }};
    color: {{ on_selection }};
}

/* Common Controls & Inputs */
button {
    background-color: {{ surface_raised }};
    color: {{ foreground }};
}
button:hover {
    border-color: {{ border_focused }};
}
button:checked,
button:active {
    background-color: {{ selection }};
    border: 1px solid {{ border_focused }};
    color: {{ on_selection }};
}

/* Override adw-gtk3 stripping left/right borders on dialog & message-dialog buttons */
dialog .dialog-action-area button,
messagedialog .dialog-action-area button,
messagedialog.csd .dialog-action-area button,
.dialog-action-area button {
    border-style: solid;
    border-width: 1px;
    border-color: {{ border }};
}
dialog .dialog-action-area button:hover,
messagedialog .dialog-action-area button:hover,
messagedialog.csd .dialog-action-area button:hover,
.dialog-action-area button:hover {
    border-color: {{ border_focused }};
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
    background-color: {{ surface_sunken }};
    border: 1px solid @popup_border_color;
    box-shadow: none;
}

menu separator,
.menu separator,
.context-menu separator {
    background-color: {{ divider }};
    min-height: 1px;
    margin: 4px 0;
}

entry,
spinbutton {
    background-color: {{ surface_sunken }};
    color: {{ foreground }};
    border-color: {{ border }};
}
entry:focus,
entry:focus-within,
spinbutton:focus-within {
    border-color: {{ border_focused }};
    outline-color: {{ border_focused }};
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
    color: {{ on_selection }};
}

treeview.view:hover:not(:selected),
row:hover:not(:selected),
placessidebar row:hover:not(:selected),
modelbutton:hover,
menuitem:hover {
    background-color: {{ surface_raised }};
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
    background-color: alpha({{ text_subtle }}, 0.55);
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
scale > trough > slider,
scale.marks-before:not(.marks-after) > trough > slider,
scale.marks-after:not(.marks-before) > trough > slider {
    background-image: none;
    background-color: {{ foreground }};
    border: 2px solid {{ accent }};
    box-shadow: none;
}
scale slider:hover,
scale > trough > slider:hover {
    background-color: {{ title }};
    border-color: {{ accent }};
}
scale slider:active,
scale > trough > slider:active {
    background-color: {{ accent }};
    border-color: {{ accent }};
}
scale.marks-before:not(.marks-after) > trough > slider:disabled,
scale.marks-after:not(.marks-before) > trough > slider:disabled {
    box-shadow: none;
}

/* Notebook Active Tab Indicator */
notebook > header.top > tabs > tab:checked {
    box-shadow: inset 0 -3px {{ border_focused }};
    color: {{ title }};
}
notebook > header.bottom > tabs > tab:checked {
    box-shadow: inset 0 3px {{ border_focused }};
    color: {{ title }};
}
notebook > header.left > tabs > tab:checked {
    box-shadow: inset -3px 0 {{ border_focused }};
    color: {{ title }};
}
notebook > header.right > tabs > tab:checked {
    box-shadow: inset 3px 0 {{ border_focused }};
    color: {{ title }};
}
notebook > header tab:checked {
    color: {{ title }};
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
