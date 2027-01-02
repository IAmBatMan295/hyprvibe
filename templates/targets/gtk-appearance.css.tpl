window,
dialog,
messagedialog,
popover,
menu,
tooltip {
    font-family: "{{ gtk_font_escaped }}", sans-serif;
    font-size: {{ gtk_pt_size }}pt;{{ gtk_weight_css }}
}

window.background,
dialog.background,
messagedialog.background {
    border-radius: {{ win_r }}px;
}

decoration,
popover > contents,
menu,
tooltip,
tooltip.background {
    border-radius: {{ win_r }}px;
}

button,
button:focus,
button:hover,
button:active,
button.default,
button.suggested-action,
button.destructive-action,
messagedialog .dialog-action-area button,
entry,
entry:focus,
spinbutton,
combobox > box > button.combo,
menuitem,
menu menuitem,
menuitem:hover,
menubar > item,
modelbutton,
modelbutton:hover,
popover modelbutton,
.card,
card,
row,
listbox row,
selection,
notebook tab,
headerbar,
frame > border {
    border-radius: {{ ctrl_r }}px;
}

/* Keep sidebar Places/Devices/Network rows sharp & edge-to-edge regardless of rounding */
treeview.view,
treeview.view:selected,
treeview.view:hover,
.shortcuts-pane treeview,
.shortcuts-pane treeview:selected,
.shortcuts-pane treeview:hover,
placessidebar row,
placessidebar row:selected,
placessidebar row:hover {
    border-radius: 0;
}

check,
radio,
scrollbar slider,
progressbar,
progressbar > trough,
progressbar > trough > progress,
scale > trough,
scale > trough > highlight,
scale slider,
scale > trough > slider,
scale.horizontal.marks-before > trough > slider,
scale.horizontal.marks-after > trough > slider,
scale.horizontal.marks-before.marks-after > trough > slider,
scale.vertical.marks-before > trough > slider,
scale.vertical.marks-after > trough > slider {
    border-radius: {{ small_r }}px;
}

switch,
switch > slider {
    border-radius: {{ switch_r }}px;
}
