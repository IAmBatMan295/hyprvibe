#![enable(implicit_some)]
#![enable(unwrap_newtypes)]
#![enable(unwrap_variant_newtypes)]
// HyprVibe rmpc 0.12+ theme (welded-border queue, cover art card, two-row transport dock)
(
    default_album_art_path: None,
    format_tag_separator: " · ",
    browser_column_widths: [22, 38, 40],

    background_color: None,
    text_color: "{{ foreground }}",
    header_background_color: None,
    modal_background_color: "{{ surface_sunken }}",
    modal_backdrop: true,

    preview_label_style: (fg: "{{ accent_alt }}", modifiers: "Bold"),
    preview_metadata_group_style: (fg: "{{ title }}", modifiers: "Bold"),

    tab_bar: (
        active_style: (fg: "{{ on_accent }}", bg: "{{ accent }}", modifiers: "Bold"),
        inactive_style: (fg: "{{ text_subtle }}", bg: None),
    ),

    highlighted_item_style: (fg: "{{ on_selection }}", bg: "{{ selection }}", modifiers: "Bold"),
    current_item_style: (fg: "{{ surface }}", bg: "{{ title }}", modifiers: "Bold"),

    borders_style: (fg: "{{ border }}"),
    highlight_border_style: (fg: "{{ border_focused }}"),

    level_styles: (
        info:  (fg: "{{ info }}", bg: "{{ surface_sunken }}", modifiers: "Bold"),
        warn:  (fg: "{{ warning }}", bg: "{{ surface_sunken }}", modifiers: "Bold"),
        error: (fg: "{{ error }}", bg: "{{ surface_sunken }}", modifiers: "Bold"),
        debug: (fg: "{{ success }}", bg: "{{ surface_sunken }}"),
        trace: (fg: "{{ text_disabled }}", bg: "{{ surface_sunken }}"),
    ),

    symbols: (
        song: "󰝚 ",
        dir: " ",
        playlist: "󰲸 ",
        marker: "▍ ",
        ellipsis: "…",
    ),

    progress_bar: (
        symbols: ["▌", "▌", "▌", "▌", "▌"],
        track_style: (fg: "{{ divider }}"),
        elapsed_style: (fg: "{{ accent }}"),
        thumb_style: (fg: "{{ title }}", modifiers: "Bold"),
        use_track_when_empty: true,
    ),

    scrollbar: (
        symbols: ["│", "┃", "", ""],
        track_style: (fg: "{{ divider }}"),
        ends_style: (fg: "{{ divider }}"),
        thumb_style: (fg: "{{ accent }}"),
    ),

    // STRICT QUEUE COLUMNS: 1. Position  2. Filename  3. Artist  4. Duration
    song_table_format: [
        (
            prop: (
                kind: Group([
                    (kind: Property(Position), style: (fg: "{{ text_subtle }}"),
                        highlighted_item_style: (fg: "{{ on_selection }}", bg: "{{ selection }}", modifiers: "Bold"),
                        default: (kind: Text("-"))
                    ),
                    (kind: Text("  ")),
                ]),
                highlighted_item_style: (fg: "{{ on_selection }}", bg: "{{ selection }}", modifiers: "Bold"),
            ),
            label_prop: (kind: Text("#  "), style: (fg: "{{ text_subtle }}", modifiers: "Bold")),
            width: "6",
            alignment: Right,
        ),
        (
            prop: (kind: Property(Filename), style: (fg: "{{ foreground }}"),
                highlighted_item_style: (fg: "{{ on_selection }}", bg: "{{ selection }}", modifiers: "Bold"),
                default: (kind: Text("-"))
            ),
            label_prop: (kind: Text("FILE"), style: (fg: "{{ text_subtle }}", modifiers: "Bold")),
            width: "56%",
            alignment: Left,
        ),
        (
            prop: (
                kind: Group([
                    (kind: Text("  ")),
                    (kind: Property(Artist), style: (fg: "{{ text_subtle }}"),
                        highlighted_item_style: (fg: "{{ on_selection }}", bg: "{{ selection }}", modifiers: "Bold"),
                        default: (kind: Text("—"))
                    ),
                ]),
                highlighted_item_style: (fg: "{{ on_selection }}", bg: "{{ selection }}", modifiers: "Bold"),
            ),
            label_prop: (kind: Text("  ARTIST"), style: (fg: "{{ text_subtle }}", modifiers: "Bold")),
            width: "30%",
            alignment: Left,
        ),
        (
            prop: (
                kind: Group([
                    (kind: Text("  ")),
                    (kind: Property(Duration), style: (fg: "{{ text_subtle }}"),
                        highlighted_item_style: (fg: "{{ on_selection }}", bg: "{{ selection }}", modifiers: "Bold"),
                        default: (kind: Text("-"))
                    ),
                ]),
                highlighted_item_style: (fg: "{{ on_selection }}", bg: "{{ selection }}", modifiers: "Bold"),
            ),
            label_prop: (kind: Text("TIME"), style: (fg: "{{ text_subtle }}", modifiers: "Bold")),
            width: "9",
            alignment: Right,
        ),
    ],

    browser_song_format: [
        (kind: Property(Filename), style: (fg: "{{ foreground }}")),
    ],

    // Symmetrical outer margin: 2 cols left/right (~33px) matches native top/bottom grid margin (~27px)
    layout: Split(
        direction: Horizontal,
        panes: [
            (size: "2", pane: Pane(Empty())),
            (
                size: "100%",
                pane: Split(
                    direction: Vertical,
                    panes: [
                        // Framed Tabs header
                        (
                            size: "3",
                            borders: "ALL",
                            border_symbols: Plain,
                            border_title: [(kind: Text(" RMPC "))],
                            border_title_alignment: Left,
                            pane: Split(
                                direction: Horizontal,
                                panes: [
                                    (size: "100%", pane: Pane(Tabs)),
                                    (size: "10", pane: Component("input_mode")),
                                ],
                            ),
                        ),
                        // Main workspace (Left COVER card + gap + Right welded QUEUE card)
                        (
                            size: "100%",
                            pane: Pane(TabContent),
                        ),
                        // Framed Transport & Scrubber Dock (2 breathing rows borrowed from Queue: 28 -> 26 rows)
                        (
                            size: "6",
                            borders: "ALL",
                            border_symbols: Plain,
                            border_title: [
                                (kind: Text(" ")),
                                (kind: Property(Status(StateV2(
                                    playing_label: "󰐊 PLAYING",
                                    paused_label:  "󰏤 PAUSED",
                                    stopped_label: "󰓛 STOPPED",
                                    playing_style: (fg: "{{ accent }}", modifiers: "Bold"),
                                    paused_style:  (fg: "{{ warning }}", modifiers: "Bold"),
                                    stopped_style: (fg: "{{ text_disabled }}"),
                                )))),
                                (kind: Text(" · "), style: (fg: "{{ text_subtle }}")),
                                (kind: Property(Status(Bitrate)), style: (fg: "{{ foreground }}", modifiers: "Bold")),
                                (kind: Text(" kbps "), style: (fg: "{{ text_subtle }}")),
                            ],
                            border_title_alignment: Left,
                            pane: Split(
                                direction: Vertical,
                                panes: [
                                    (size: "1", pane: Pane(Empty())),
                                    (size: "1", pane: Component("scrubber_row")),
                                    (size: "1", pane: Pane(Empty())),
                                    (size: "1", pane: Component("meta_row")),
                                ],
                            ),
                        ),
                    ],
                ),
            ),
            (size: "2", pane: Pane(Empty())),
        ],
    ),

    components: {
        "input_mode": Pane(Property(
            content: [
                (kind: Transform(Replace(content: (kind: Property(Status(InputMode()))), replacements: [
                    (match: "Normal", replace: (kind: Text(" NORMAL "), style: (fg: "{{ text_subtle }}"))),
                    (match: "Insert", replace: (kind: Text(" INSERT "), style: (fg: "{{ on_accent }}", bg: "{{ accent }}", modifiers: "Bold"))),
                ]))),
            ],
            align: Right,
        )),
        "scrubber_row": Split(
            direction: Horizontal,
            panes: [
                (size: "1", pane: Pane(Empty())),
                (size: "7", pane: Pane(Property(content: [(kind: Property(Status(Elapsed)), style: (fg: "{{ title }}", modifiers: "Bold"))], align: Left))),
                (size: "100%", pane: Pane(ProgressBar)),
                (size: "7", pane: Pane(Property(content: [(kind: Property(Status(Duration)), style: (fg: "{{ text_subtle }}"))], align: Right))),
                (size: "1", pane: Pane(Empty())),
            ],
        ),
        "meta_row": Split(
            direction: Horizontal,
            panes: [
                (size: "1", pane: Pane(Empty())),
                (
                    size: "100%",
                    pane: Pane(Property(
                        content: [
                            (kind: Property(Song(Title)), style: (fg: "{{ title }}", modifiers: "Bold"),
                                default: (kind: Property(Song(Filename)), style: (fg: "{{ title }}", modifiers: "Bold"))
                            ),
                            (kind: Text("  —  "), style: (fg: "{{ text_subtle }}")),
                            (kind: Property(Song(Artist)), style: (fg: "{{ accent_alt }}"),
                                default: (kind: Text("—"), style: (fg: "{{ text_subtle }}"))
                            ),
                        ],
                        align: Left,
                        scroll_speed: 5,
                    )),
                ),
                (size: "2", pane: Pane(Empty())),
                (size: "46", pane: Component("playback_modes")),
                (
                    size: "3",
                    pane: Pane(Property(content: [(kind: Text(" │ "), style: (fg: "{{ divider }}"))], align: Center)),
                ),
                (size: "21", pane: Component("volume_slider")),
                (size: "1", pane: Pane(Empty())),
            ],
        ),
        "volume_slider": Split(
            direction: Horizontal,
            panes: [
                (size: "2", pane: Pane(Property(content: [(kind: Text("󰕾 "), style: (fg: "{{ text_subtle }}"))]))),
                (
                    size: "100%",
                    pane: Pane(Volume(kind: Slider(
                        symbols: (start: "[", filled: "◼", thumb: "◼", track: "◼", end: "]"),
                        track_style: (fg: "{{ divider }}"),
                        filled_style: (fg: "{{ accent }}"),
                        thumb_style: (fg: "{{ title }}", modifiers: "Bold"),
                    ))),
                ),
                (size: "5", pane: Pane(Property(content: [
                    (kind: Text(" ")),
                    (kind: Property(Status(Volume)), style: (fg: "{{ foreground }}", modifiers: "Bold")),
                    (kind: Text("%"), style: (fg: "{{ text_subtle }}")),
                ], align: Right))),
            ],
        ),
        "playback_modes": Pane(Property(
            content: [
                (kind: Property(Status(RepeatV2(
                    on_label: "󰑖 repeat", off_label: "󰑖 repeat",
                    on_style: (fg: "{{ accent }}", modifiers: "Bold"),
                    off_style: (fg: "{{ text_disabled }}"),
                )))),
                (kind: Text("  "), style: (fg: "{{ text_subtle }}")),
                (kind: Property(Status(RandomV2(
                    on_label: "󰒝 random", off_label: "󰒝 random",
                    on_style: (fg: "{{ accent }}", modifiers: "Bold"),
                    off_style: (fg: "{{ text_disabled }}"),
                )))),
                (kind: Text("  "), style: (fg: "{{ text_subtle }}")),
                (kind: Property(Status(SingleV2(
                    on_label: "󰎤 single", off_label: "󰎦 single",
                    oneshot_label: "󰇊 single·1", off_oneshot_label: "󰎦 single",
                    on_style: (fg: "{{ accent }}", modifiers: "Bold"),
                    off_style: (fg: "{{ text_disabled }}"),
                    oneshot_style: (fg: "{{ warning }}", modifiers: "Bold"),
                )))),
                (kind: Text("  "), style: (fg: "{{ text_subtle }}")),
                (kind: Property(Status(ConsumeV2(
                    on_label: "󰮯 consume", off_label: "󰮯 consume",
                    oneshot_label: "󰮯 consume·1",
                    on_style: (fg: "{{ accent }}", modifiers: "Bold"),
                    off_style: (fg: "{{ text_disabled }}"),
                    oneshot_style: (fg: "{{ warning }}", modifiers: "Bold"),
                )))),
            ],
            align: Right,
        )),
    },
)
