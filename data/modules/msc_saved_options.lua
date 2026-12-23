-- msc_saved_options.lua - For TachyCapture - By TyRaS-SW
-- Quick Options and Menu Options (Themes / Settings) that are remembered between sessions.
-- The menu draws the disk icon on each of these cards.
--
-- Data only. Rules:
--   * "id" is the card's exact English label, the same text given to quickcard() in
--     msc_overlay.lua. The match is exact (case and spaces included), so a renamed card
--     stops matching and msc_overlay.lua writes a warning to the mpv log at start-up.
--   * "file" is where the choice is stored. It is documentation only (nothing reads it).
--   * Options that come from menu.conf are NOT listed here: put  menusave="yes"  at the
--     end of their line in menu.conf instead.

return {
    -- Quick Options + Menu Options > Settings
    quick = {
        { id = "Switch Language",             file = "user/OSDLang.dat" },
        { id = "Keep Menu Open",              file = "user/menu/auto_hide_disabled.txt" },
        { id = "Disable Date Themes",         file = "user/menu/seasonal_themes_disabled.txt" },
        { id = "Picture Settings",            file = "user/menu/picture_settings.txt, picture_presets.txt" },
        { id = "Convert SDR to HDR",          file = "user/menu/sdr_to_hdr.txt" },
        { id = "Change to Auto ICC Profile",  file = "user/menu/icc_profile.txt" },
        { id = "Toggle Full RGB (0-255)",     file = "user/menu/full_rgb.txt" },
    },

    -- Menu Options > Themes: every theme card is saved (user/menu/theme.txt).
    themes = true,
}
