#!/usr/bin/env python3
"""Check UI accessibility and assets for the current design."""
import json
from pathlib import Path
import re
import struct
import unittest

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "Anivibe/Resources/Assets.xcassets"


def source(relative):
    return (ROOT / relative).read_text(encoding="utf-8")


def luminance(hex_value):
    channels = [(hex_value >> shift & 255) / 255 for shift in (16, 8, 0)]
    linear = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in channels]
    return sum(a * b for a, b in zip(linear, (0.2126, 0.7152, 0.0722)))


def contrast(a, b):
    lighter, darker = sorted((luminance(a), luminance(b)), reverse=True)
    return (lighter + 0.05) / (darker + 0.05)


def accent_variants():
    asset = ASSETS / "AccentColor.colorset/Contents.json"
    colors = {}
    for row in json.loads(asset.read_text(encoding="utf-8"))["colors"]:
        mode = next((value["value"] for value in row.get("appearances", ())
                     if value["appearance"] == "luminosity"), "light")
        components = row["color"]["components"]
        colors[mode] = int("".join(components[key][2:] for key in ("red", "green", "blue")), 16)
    return colors["light"], colors["dark"]


class UIContractTests(unittest.TestCase):
    def test_default_text_and_accent_contrast_on_app_surfaces(self):
        theme = source("Anivibe/DesignSystem/Theme.swift")
        colors = {name: (int(light, 16), int(dark, 16)) for name, light, dark in re.findall(
            r"static let (\w+) = Color\(light: 0x([A-Fa-f0-9]+), dark: 0x([A-Fa-f0-9]+)\)", theme)}
        colors["accent"] = accent_variants()
        foregrounds = ("textPrimary", "textSecondary", "success", "danger", "accent", "secondaryAccent")
        for index, mode in enumerate(("light", "dark")):
            for surface in ("background", "surface", "surfaceElevated"):
                for foreground in foregrounds:
                    with self.subTest(mode=mode, surface=surface, foreground=foreground):
                        self.assertGreaterEqual(contrast(colors[foreground][index], colors[surface][index]), 4.5)

        match = re.search(r"else \{ return Color\(light: 0x([A-Fa-f0-9]+), dark: 0x([A-Fa-f0-9]+)\) \}", theme)
        self.assertIsNotNone(match, "The default accent needs a foreground for each appearance")
        for foreground, accent in zip(match.groups(), colors["accent"]):
            self.assertGreaterEqual(contrast(int(foreground, 16), accent), 4.5)

    def test_reset_accent_uses_asset_colors_for_both_appearances(self):
        theme = source("Anivibe/DesignSystem/Theme.swift")
        accent = theme.split("static var accent:", 1)[1].split("static var onAccent:", 1)[0]
        self.assertIn("if let hex = palette.hex", accent)
        self.assertIn('return Color("AccentColor")', accent)
        settings = source("Anivibe/Features/Settings/SettingsView.swift")
        self.assertIn("settings.accentHex = nil", settings)

    def test_folder_panel_has_visible_close_and_supports_accessibility_escape(self):
        home = source("Anivibe/Features/Home/HomeView.swift")
        panel = home.split("struct FolderOverlay:", 1)[1].split("struct FolderItemView:", 1)[0]
        close = panel.split("Button(action: close)", 1)[1].split("panel(collection", 1)[0]
        self.assertIn(".frame(width: 44, height: 44)", close)
        self.assertIn('.accessibilityLabel("Закрыть папку")', close)
        self.assertIn(".accessibilityAction(.escape, close)", panel)
        self.assertIn(".accessibilityAddTraits(.isModal)", panel)

    def test_folder_grid_uses_stable_ids_and_keeps_add_action_available(self):
        home = source("Anivibe/Features/Home/HomeView.swift")
        grid = home.split("private func panel(_ collection:", 1)[1].split("struct FolderItemView:", 1)[0]
        self.assertIn(r"id: \.element.id", grid)
        self.assertIn("Button { showSearch = true }", grid)
        self.assertIn('.accessibilityLabel("Добавить аниме через поиск")', grid)

    def test_player_controls_fit_compact_width_with_labeled_icon_buttons(self):
        player = source("Anivibe/Features/Player/PlayerControlsView.swift")
        bottom = player.split("private var bottomBar:", 1)[1].split("private var videoMenu:", 1)[0]
        self.assertIn("ViewThatFits(in: .horizontal)", bottom)
        self.assertIn(".labelStyle(.iconOnly)", bottom)
        self.assertIn("Label(title, systemImage: systemImage)", bottom)
        self.assertIn(".frame(minWidth: 44, minHeight: 44)", bottom)

    def test_library_sections_are_reachable_independently_of_the_scrolling_list(self):
        library = source("Anivibe/Features/Library/LibraryView.swift")
        body = library.split("private var libraryContent:", 1)[1].split("private var sectionCounts:", 1)[0]
        self.assertIn("ToolbarItem(placement: .topBarTrailing)", body)
        self.assertIn('Picker("Раздел библиотеки", selection: $section)', body)
        self.assertEqual(body.count("ForEach(LibrarySection.allCases)"), 2)
        self.assertIn("sectionPicker(counts: counts)", body)
        self.assertIn("proxy.scrollTo(selected.id", body)
        self.assertNotIn(".navigationBarDrawer", body)

    def test_pinned_library_and_disabled_folders_respect_preferences(self):
        home = source("Anivibe/Features/Home/HomeView.swift")
        self.assertIn("if env.settings.libraryPinned { pinnedLibrary }", home)
        self.assertIn("if env.settings.foldersEnabled { folderActions }", home)
        self.assertIn("NavigationLink(value: LibrarySection.all)", home)
        self.assertIn("LibraryView(initialSection: section, embedded: true", home)

    def test_catalog_keeps_explicit_sort_and_filters_suggestions(self):
        model = source("Anivibe/Features/Catalog/CatalogViewModel.swift")
        self.assertIn("CatalogQuery(sort: .relevance)", model)
        reload = model.split("func reload(catalog:", 1)[1].split("func submitSearch(", 1)[0]
        self.assertNotIn(".sort =", reload)
        self.assertIn("query.matchesFilters($0)", model)

    def test_zero_progress_has_no_filled_segment(self):
        card = source("Anivibe/DesignSystem/Components/PosterCard.swift")
        self.assertIn(".frame(width: geo.size.width * safeValue)", card)

    def test_icon_and_logo_assets_are_valid_pngs_with_expected_dimensions(self):
        for relative, expected in (
            ("AppLogo.imageset/AppLogo.png", (600, 600)),
            ("AppIcon.appiconset/AppIcon-1024.png", (1024, 1024)),
        ):
            with self.subTest(asset=relative):
                data = (ASSETS / relative).read_bytes()
                self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n")
                self.assertEqual(struct.unpack(">II", data[16:24]), expected)


if __name__ == "__main__":
    unittest.main(verbosity=2)
