// SPDX-License-Identifier: Apache-2.0
// Smartisan (锤子) aesthetic tokens — single source of truth for the
// Revolution III design alignment.
//
// Transcription sources (all from the R1 firmware extraction, read-only):
//   E:/smartisan-duo-work/r1-analysis/decoded/framework-smartisanos/res/values/colors.xml
//   E:/smartisan-duo-work/r1-analysis/decoded/framework-smartisanos/res/values/dimens.xml
//   E:/smartisan-duo-work/r1-analysis/decoded/framework-smartisanos/res/interpolator/*
//   E:/smartisan-duo-work/r1-analysis/layout-1920x1080/20.xml  (density-20 TNT spec)
// See .work/aesthetic/smartisan-aesthetic-baseline.md for the full evidence table.
//
// Naming note: the `SA_` prefix avoids collisions with the legacy inline
// constants in EntryView.ets (SM_INK/SM_BLUE/SM_CARD/SM_GREEN already exist there).

// ---------------------------------------------------------------- color: ink
export const SA_INK = '#CC000000';          // primary_text_color
export const SA_INK_SUB = '#62000000';      // secondary_text_color
export const SA_INK_TIP = '#80000000';      // tips_or_section_title_text_color
export const SA_INK_MENU = '#B3000000';     // pop_menu_text
export const SA_INK_HINT = '#4C000000';     // input_hint_text_color
export const SA_INK_DISABLED = '#26000000'; // disabled_text_color

// ---------------------------------------------------------------- color: brand
export const SA_BLUE = '#5C89F2';           // blue_btn_color
export const SA_BLUE_LINK = '#5079D9';      // blue_highlight_link_text_color
export const SA_RED = '#D44D44';            // red_warning_failed_text_color
export const SA_RED_BTN = '#E65C53';        // red_btn_color
export const SA_GREEN = '#79AD31';          // succeed_text_color
export const SA_YELLOW = '#FFDD33';         // fav_star_color
export const SA_ORANGE = '#FFA826';         // orange

// ---------------------------------------------------------- color: surfaces
export const SA_PAGE = '#F5F5F5';           // light_bar_color / win_background.9
export const SA_CARD = '#FFFFFF';           // list item surface
export const SA_FILL = '#E6E6E6';           // light_grey_bg_color
export const SA_DIVIDER = '#14000000';      // 1px list divider
export const SA_RIPPLE = '#1F000000';       // ripple_material_light
export const SA_TOOLTIP = '#E6FFFFFF';      // tooltip_background_light
export const SA_SCRIM = '#33000000';        // overlay backdrop

// ------------------------------------------------------------------- radius
export const SA_R_CARD = 8;                 // menu_panel_bg_round_corner_radius 7.7dip
export const SA_R_ROW = 10;                 // list_item_bg_corner 10dip
export const SA_R_CHIP = 2;                 // tooltip/suw card corner 2dip

// ------------------------------------------------------------------- shadow
export const SA_SHADOW_ICON_R = 4;
export const SA_SHADOW_ICON_R_HOVER = 6;
export const SA_SHADOW_ICON_COLOR = '#1F000000';
export const SA_SHADOW_ICON_COLOR_HOVER = '#2E000000';
export const SA_SHADOW_PANEL_R = 20;
export const SA_SHADOW_PANEL_COLOR = '#33000000';
export const SA_SHADOW_CARD_R = 8;
export const SA_SHADOW_CARD_COLOR = '#14000000';

// ------------------------------------------------------------- typography
export const SA_TEXT_HERO = 20;             // large_text_size 20sp
export const SA_TEXT_TITLE = 17;            // primary_text_size 17sp
export const SA_TEXT_SUBTITLE = 16;         // semi_large_text_size 17 / medium 16
export const SA_TEXT_BODY = 15;             // secondary_text_size 15sp
export const SA_TEXT_SECONDARY = 13.5;      // tertiary_text_size 13.5sp
export const SA_TEXT_CAPTION = 12;          // small_text_size 12sp
export const SA_TEXT_TINY = 10;             // extra_small_text_size 10sp

// ------------------------------------------------------------------ motion
export const SA_DUR_FAST = 140;
export const SA_DUR_NORMAL = 180;
export const SA_DUR_PANEL = 220;