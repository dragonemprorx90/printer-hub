// Filament guide: typical temperatures and handling per material, used by
// the heater "Material" picker (fills the target, which you still confirm)
// and the Help page. Ranges are typical starting points; the spool's label
// wins. Checked by test/core_content_test.dart.

class FilamentGuide {
  final String name, family;
  final int nozzleMin, nozzleMax, bedMin, bedMax;
  final int chamber; // useful chamber temperature, 0 = none / door open
  final int dryC, dryH; // drying temperature and hours
  final bool hardened, enclosure; // needs a hardened nozzle / an enclosure
  final String note;
  const FilamentGuide(this.name, this.family, this.nozzleMin, this.nozzleMax, this.bedMin, this.bedMax, this.chamber,
      this.dryC, this.dryH, this.note,
      {this.hardened = false, this.enclosure = false});

  /// Middle of the nozzle range, rounded to 5 °C: a sensible first target.
  int get nozzle => ((nozzleMin + nozzleMax) / 2 / 5).round() * 5;
  int get bed => ((bedMin + bedMax) / 2 / 5).round() * 5;
}

/// Guide entries whose name, family or note contains [q] (case-insensitive).
List<FilamentGuide> searchMaterials(String q) {
  final s = q.trim().toLowerCase();
  return [
    for (final m in materials)
      if (s.isEmpty || m.name.toLowerCase().contains(s) || m.family.toLowerCase().contains(s) || m.note.toLowerCase().contains(s)) m,
  ];
}

/// The guide entry best matching a spool or slicer material name ("PETG
/// Basic" -> PETG, "Generic PETG-CF" -> PETG-CF), or null.
FilamentGuide? materialFor(String? name) {
  final n = (name ?? '').trim().toUpperCase();
  if (n.isEmpty) return null;
  FilamentGuide? best;
  for (final m in materials) {
    final k = m.name.toUpperCase();
    if (n == k) return m;
    // The longest name found as a whole word in the label wins.
    if (RegExp('(^|[^A-Z0-9+])${RegExp.escape(k)}(\$|[^A-Z0-9+-])').hasMatch(n) && (best == null || k.length > best.name.length)) {
      best = m;
    }
  }
  return best;
}

const materials = <FilamentGuide>[
  // PLA
  FilamentGuide('PLA', 'PLA', 190, 220, 50, 65, 0, 45, 6, 'The easy default. Full part cooling; keep the door open.'),
  FilamentGuide('PLA+', 'PLA', 200, 230, 55, 65, 0, 45, 6, 'Tougher PLA blend; a little hotter than plain PLA.'),
  FilamentGuide('High-speed PLA', 'PLA', 210, 240, 55, 65, 0, 45, 6, 'Flows faster; run it hotter when printing fast.'),
  FilamentGuide('Matte PLA', 'PLA', 200, 225, 55, 65, 0, 45, 6, 'Chalky finish; slightly more brittle.'),
  FilamentGuide('Silk PLA', 'PLA', 200, 230, 55, 65, 0, 45, 6, 'Shiny; print slower and hotter for the best sheen. Weak layer bonds.'),
  FilamentGuide('Dual-colour silk PLA', 'PLA', 205, 230, 55, 65, 0, 45, 6, 'Co-extruded colours; the look depends on the angle of the walls.'),
  FilamentGuide('Rainbow PLA', 'PLA', 195, 225, 55, 65, 0, 45, 6, 'Colour changes along the spool; bigger parts show more of it.'),
  FilamentGuide('Translucent PLA', 'PLA', 195, 220, 55, 65, 0, 45, 6, 'Fewer walls and no infill look clearest.'),
  FilamentGuide('Sparkle PLA', 'PLA', 195, 220, 55, 65, 0, 45, 6, 'Glitter hides layer lines; mildly abrasive over time.'),
  FilamentGuide('Marble PLA', 'PLA', 195, 220, 55, 65, 0, 45, 6, 'Speckled stone look; prints like PLA.'),
  FilamentGuide('Wood PLA', 'PLA', 190, 220, 50, 60, 0, 45, 6, 'Use a 0.6 mm nozzle to avoid clogs; hotter gives darker wood.', hardened: true),
  FilamentGuide('Glow PLA', 'PLA', 200, 225, 55, 65, 0, 45, 6, 'The glow powder wears brass nozzles quickly.', hardened: true),
  FilamentGuide('Metal-filled PLA', 'PLA', 195, 220, 50, 60, 0, 45, 6, 'Heavy and abrasive; polish for a metal look.', hardened: true),
  FilamentGuide('PLA-CF', 'PLA', 210, 240, 55, 65, 0, 50, 6, 'Stiff, matte, abrasive.', hardened: true),
  FilamentGuide('PLA-GF', 'PLA', 210, 240, 55, 65, 0, 50, 6, 'Glass fibre: stiff, abrasive.', hardened: true),
  FilamentGuide('Tough PLA', 'PLA', 205, 230, 55, 65, 0, 45, 6, 'Impact-modified; less brittle than PLA.'),
  FilamentGuide('Heat-resistant PLA', 'PLA', 205, 230, 55, 65, 0, 50, 6, 'Anneal after printing for heat resistance; parts shrink a little.'),
  FilamentGuide('Lightweight PLA', 'PLA', 210, 260, 55, 65, 0, 45, 6, 'Foams when hot: higher temperature and lower flow make lighter parts.'),
  FilamentGuide('Recycled PLA', 'PLA', 195, 220, 55, 65, 0, 45, 6, 'Colour and diameter can vary more between spools.'),
  FilamentGuide('Conductive PLA', 'PLA', 210, 230, 55, 65, 0, 45, 6, 'Carbon-filled and brittle; for touch pads and low currents.', hardened: true),
  FilamentGuide('Magnetic iron PLA', 'PLA', 195, 220, 55, 65, 0, 45, 6, 'Iron powder rusts when wet; abrasive.', hardened: true),
  FilamentGuide('Stone PLA', 'PLA', 195, 220, 55, 65, 0, 45, 6, 'Mineral filler; use 0.6 mm or bigger.', hardened: true),
  FilamentGuide('Cork PLA', 'PLA', 200, 220, 50, 60, 0, 45, 6, 'Cork filler; use a 0.6 mm nozzle.', hardened: true),
  FilamentGuide('Ceramic-filled PLA', 'PLA', 200, 225, 55, 65, 0, 45, 6, 'Mineral look; abrasive.', hardened: true),
  // PETG and friends
  FilamentGuide('PETG', 'PETG', 225, 250, 70, 85, 0, 65, 6, 'Tough and a bit flexible. Less fan than PLA; use glue or a textured plate, it sticks hard to smooth PEI.'),
  FilamentGuide('PETG HF', 'PETG', 230, 260, 70, 80, 0, 65, 6, 'High-flow PETG for fast printing.'),
  FilamentGuide('Matte PETG', 'PETG', 230, 250, 70, 80, 0, 65, 6, 'Low-gloss PETG.'),
  FilamentGuide('Translucent PETG', 'PETG', 225, 245, 70, 80, 0, 65, 6, 'Clearest with slow speed and no infill.'),
  FilamentGuide('PETG-CF', 'PETG', 240, 270, 70, 85, 0, 65, 8, 'Stiff, matte, abrasive.', hardened: true),
  FilamentGuide('PETG-GF', 'PETG', 240, 270, 70, 85, 0, 65, 8, 'Glass fibre: stiff, abrasive.', hardened: true),
  FilamentGuide('PETG ESD', 'PETG', 240, 260, 70, 85, 0, 65, 8, 'Static-dissipative for electronics.', hardened: true),
  FilamentGuide('rPETG', 'PETG', 225, 250, 70, 80, 0, 65, 6, 'Recycled PETG.'),
  FilamentGuide('PCTG', 'PETG', 240, 265, 70, 90, 0, 65, 6, 'Clearer and tougher than PETG.'),
  FilamentGuide('CPE', 'PETG', 240, 260, 70, 85, 0, 65, 6, 'Co-polyester; chemical resistant.'),
  FilamentGuide('CPE HT', 'PETG', 270, 290, 90, 100, 0, 65, 6, 'High-temperature co-polyester.'),
  FilamentGuide('PET', 'PET', 240, 270, 70, 85, 0, 65, 6, 'Rigid; dries slowly, keep it sealed.'),
  FilamentGuide('PET-CF', 'PET', 270, 300, 70, 100, 0, 80, 8, 'Very stiff, low warp; abrasive.', hardened: true),
  FilamentGuide('PET-GF', 'PET', 270, 300, 70, 100, 0, 80, 8, 'Stiff; abrasive.', hardened: true),
  FilamentGuide('Support PLA', 'Support', 200, 225, 55, 65, 0, 45, 6, 'Breakaway interface for PLA parts.'),
  FilamentGuide('Support PETG', 'Support', 235, 255, 70, 80, 0, 65, 6, 'Breakaway interface for PETG parts.'),
  // ABS, ASA, styrenics
  FilamentGuide('ABS', 'ABS', 240, 260, 90, 110, 45, 80, 4, 'Warps without a warm enclosure. Low fan. Fumes: ventilate.', enclosure: true),
  FilamentGuide('ABS+', 'ABS', 240, 260, 90, 110, 45, 80, 4, 'Easier ABS blend; still needs an enclosure.', enclosure: true),
  FilamentGuide('ABS-GF', 'ABS', 250, 270, 90, 110, 45, 80, 4, 'Less warping, stiffer; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('ABS-CF', 'ABS', 250, 270, 90, 110, 45, 80, 4, 'Stiff and matte; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('ABS ESD', 'ABS', 250, 270, 95, 110, 45, 80, 4, 'Static-dissipative.', hardened: true, enclosure: true),
  FilamentGuide('ABS-FR', 'ABS', 245, 265, 95, 110, 45, 80, 4, 'Flame retardant.', enclosure: true),
  FilamentGuide('ASA', 'ASA', 240, 265, 90, 110, 45, 80, 4, 'UV-stable ABS cousin for outdoor parts. Enclosure, low fan.', enclosure: true),
  FilamentGuide('ASA-CF', 'ASA', 250, 270, 90, 110, 45, 80, 4, 'Stiff outdoor material; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('ASA-GF', 'ASA', 250, 270, 90, 110, 45, 80, 4, 'Stiff outdoor material; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('Lightweight ASA', 'ASA', 230, 270, 90, 105, 45, 80, 4, 'Foaming ASA for light parts (RC planes).', enclosure: true),
  FilamentGuide('HIPS', 'HIPS', 230, 250, 90, 110, 45, 70, 4, 'Light; dissolves in limonene, so it doubles as ABS support.', enclosure: true),
  FilamentGuide('PMMA', 'Acrylic', 240, 260, 90, 110, 45, 80, 4, 'Acrylic: clear and hard, brittle.', enclosure: true),
  // Polycarbonate
  FilamentGuide('PC', 'PC', 260, 300, 100, 120, 60, 80, 8, 'Very tough and heat resistant. Hot enclosure; warps a lot.', enclosure: true),
  FilamentGuide('PC-ABS', 'PC', 250, 280, 100, 115, 50, 80, 6, 'Easier than pure PC; tough.', enclosure: true),
  FilamentGuide('PC-CF', 'PC', 270, 300, 100, 120, 60, 80, 8, 'Stiff and heat resistant; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('PC-PBT', 'PC', 250, 270, 90, 110, 50, 80, 6, 'Chemical-resistant PC blend.', enclosure: true),
  FilamentGuide('PC-FR', 'PC', 260, 290, 100, 120, 60, 80, 8, 'Flame-retardant PC.', enclosure: true),
  // Nylons and engineering
  FilamentGuide('PA6', 'Nylon', 250, 280, 70, 100, 50, 80, 12, 'Very tough; soaks up moisture fast. Dry before every print, glue stick on the plate.', enclosure: true),
  FilamentGuide('PA12', 'Nylon', 240, 270, 70, 90, 45, 80, 8, 'Absorbs less water than PA6.', enclosure: true),
  FilamentGuide('PA11', 'Nylon', 240, 270, 70, 90, 45, 80, 8, 'Bio-based nylon; flexible and tough.', enclosure: true),
  FilamentGuide('PA-CF', 'Nylon', 260, 290, 80, 100, 50, 80, 12, 'Stiff, strong, low warp; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('PA6-CF', 'Nylon', 270, 300, 80, 100, 60, 80, 12, 'Stiff and heat resistant; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('PA6-GF', 'Nylon', 260, 290, 80, 100, 50, 80, 12, 'Tough and stiff; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('PA12-CF', 'Nylon', 250, 280, 80, 100, 50, 80, 10, 'Stiff, absorbs less water; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('PAHT-CF', 'Nylon', 280, 310, 90, 110, 60, 80, 12, 'High-temperature nylon; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('PPA-CF', 'Nylon', 290, 320, 100, 120, 60, 100, 8, 'Very stiff and heat resistant; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('PPA-GF', 'Nylon', 290, 320, 100, 120, 60, 100, 8, 'Heat resistant; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('PPS', 'Engineering', 300, 320, 100, 120, 60, 100, 8, 'Chemical and flame resistant.', enclosure: true),
  FilamentGuide('PPS-CF', 'Engineering', 310, 340, 110, 130, 70, 100, 8, 'Needs an all-metal high-temperature hotend; abrasive.', hardened: true, enclosure: true),
  FilamentGuide('PBT', 'Engineering', 240, 270, 80, 100, 40, 80, 6, 'Chemical resistant.', enclosure: true),
  FilamentGuide('POM', 'Engineering', 210, 230, 100, 130, 40, 80, 4, 'Slippery (gears); very hard to stick to the bed.', enclosure: true),
  FilamentGuide('PVDF', 'Engineering', 240, 260, 90, 110, 50, 80, 6, 'Chemical-resistant fluoropolymer.', enclosure: true),
  FilamentGuide('PP', 'Polyolefin', 220, 250, 80, 100, 0, 55, 6, 'Light and chemical resistant; sticks only to PP tape or special sheets.'),
  FilamentGuide('PP-GF', 'Polyolefin', 230, 260, 80, 100, 0, 55, 6, 'Stiffer PP; abrasive.', hardened: true),
  FilamentGuide('PP-CF', 'Polyolefin', 230, 260, 80, 100, 0, 55, 6, 'Stiffer PP; abrasive.', hardened: true),
  FilamentGuide('HDPE', 'Polyolefin', 230, 260, 90, 110, 0, 55, 6, 'Waxy; warps and sticks poorly.'),
  FilamentGuide('PEI 9085', 'High temp', 350, 380, 140, 160, 90, 150, 4, 'Needs a 400 °C hotend and a hot chamber; most hobby printers can\'t.', enclosure: true),
  FilamentGuide('PEI 1010', 'High temp', 370, 400, 150, 180, 100, 150, 4, 'Needs an industrial-class printer.', enclosure: true),
  FilamentGuide('PEEK', 'High temp', 380, 420, 120, 150, 90, 150, 4, 'Needs an industrial-class printer.', enclosure: true),
  FilamentGuide('PEKK', 'High temp', 350, 380, 120, 140, 90, 150, 4, 'Needs an industrial-class printer.', enclosure: true),
  // Flexibles
  FilamentGuide('TPU 95A', 'Flexible', 210, 240, 40, 60, 0, 55, 6, 'Flexible. Slow down (about 30 mm/s or less), low retraction.'),
  FilamentGuide('TPU 90A', 'Flexible', 215, 235, 40, 60, 0, 55, 6, 'Softer than 95A; slower still.'),
  FilamentGuide('TPU 85A', 'Flexible', 215, 235, 40, 60, 0, 55, 6, 'Very soft; direct drive only, very slow.'),
  FilamentGuide('TPU 64D', 'Flexible', 220, 240, 40, 60, 0, 55, 6, 'Firm flexible; easier than soft TPU.'),
  FilamentGuide('High-speed TPU', 'Flexible', 220, 240, 40, 60, 0, 55, 6, 'TPU made for faster printing.'),
  FilamentGuide('Foaming TPU', 'Flexible', 220, 260, 40, 60, 0, 55, 6, 'Hotter = softer and lighter.'),
  FilamentGuide('TPU-CF', 'Flexible', 220, 245, 40, 60, 0, 55, 6, 'Firmer TPU; abrasive.', hardened: true),
  FilamentGuide('TPE', 'Flexible', 210, 230, 40, 60, 0, 55, 6, 'Rubber-like; slow and with almost no retraction.'),
  FilamentGuide('TPC', 'Flexible', 220, 240, 50, 70, 0, 55, 6, 'Flexible co-polyester.'),
  FilamentGuide('PEBA', 'Flexible', 220, 245, 40, 60, 0, 60, 6, 'Springy, very light.'),
  // Support and soluble
  FilamentGuide('PVA', 'Support', 185, 215, 45, 60, 0, 50, 8, 'Water-soluble support; keep it very dry.'),
  FilamentGuide('BVOH', 'Support', 200, 220, 55, 70, 0, 50, 8, 'Water-soluble, dissolves faster than PVA.'),
  FilamentGuide('Breakaway support', 'Support', 220, 240, 55, 80, 0, 55, 6, 'Snaps off PLA/PETG/ABS parts.'),
  FilamentGuide('Support for PA/PET', 'Support', 250, 280, 70, 100, 0, 80, 8, 'Interface support for nylon and PET.'),
  // Bio and low temperature
  FilamentGuide('PHA', 'Bio', 180, 210, 50, 60, 0, 45, 6, 'Biodegradable; a little flexible.'),
  FilamentGuide('PCL', 'Bio', 60, 100, 0, 30, 0, 35, 6, 'Melts in hot water; for 3D pens and moulding.'),
  // Metal fill
  FilamentGuide('Copper fill', 'Metal fill', 200, 220, 50, 60, 0, 45, 6, 'Very heavy; polishes to a copper shine.', hardened: true),
  FilamentGuide('Bronze fill', 'Metal fill', 200, 220, 50, 60, 0, 45, 6, 'Very heavy; polishes to a bronze shine.', hardened: true),
  FilamentGuide('Steel fill', 'Metal fill', 200, 220, 50, 60, 0, 45, 6, 'Heavy; can rust.', hardened: true),
  FilamentGuide('316L sinterable', 'Metal fill', 230, 250, 90, 110, 0, 60, 4, 'Printed, then sintered by a service; very abrasive.', hardened: true),
];
