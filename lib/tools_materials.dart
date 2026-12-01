// Filament reference: typical settings and handling for common materials.
// Pure data and helpers, no Flutter, so the calculators and tests share it.
//
// ponytail: typical values from maker data sheets, rounded. The spool's own
// label always wins; the UI says so.

class Filament {
  final String name, family;

  /// g/cm³.
  final double density;

  /// °C ranges.
  final (int, int) nozzle, bed;

  /// Chamber °C that helps, or 0 when an open printer is fine.
  final int chamber;
  final bool enclosure, abrasive, flexible, soluble;

  /// Drying: °C and hours.
  final int dryC, dryH;

  /// Part cooling fan % range.
  final (int, int) fan;

  /// Typical max volumetric flow on a fast hotend, mm³/s.
  final double flow;

  /// Rough heat deflection temperature, °C (when parts soften).
  final int hdt;

  /// 1 (easy) .. 5 (hard).
  final int difficulty;
  final String use, tips;
  final List<String> surfaces;
  const Filament(
    this.name,
    this.family, {
    required this.density,
    required this.nozzle,
    required this.bed,
    this.chamber = 0,
    this.enclosure = false,
    this.abrasive = false,
    this.flexible = false,
    this.soluble = false,
    required this.dryC,
    required this.dryH,
    required this.fan,
    required this.flow,
    required this.hdt,
    required this.difficulty,
    required this.use,
    required this.tips,
    this.surfaces = const ['Textured PEI', 'Smooth PEI'],
  });

  int get nozzleMid => ((nozzle.$1 + nozzle.$2) / 2 / 5).round() * 5;
  int get bedMid => ((bed.$1 + bed.$2) / 2 / 5).round() * 5;
}

const materials = <Filament>[
  Filament('PLA', 'PLA',
      density: 1.24, nozzle: (190, 230), bed: (50, 65), dryC: 50, dryH: 4, fan: (80, 100), flow: 22, hdt: 55,
      difficulty: 1,
      use: 'Prototypes, models, decor, most everyday prints.',
      tips: 'Keep the door or lid open on an enclosed printer, or it can clog from heat creep.',
      surfaces: ['Textured PEI', 'Smooth PEI', 'Cool plate']),
  Filament('PLA+ / Tough PLA', 'PLA',
      density: 1.23, nozzle: (205, 235), bed: (55, 65), dryC: 50, dryH: 4, fan: (80, 100), flow: 20, hdt: 58,
      difficulty: 1,
      use: 'Functional parts that need a bit more toughness than PLA.',
      tips: 'Prints 5–10 °C hotter than plain PLA. Same cooling.'),
  Filament('High-speed PLA', 'PLA',
      density: 1.24, nozzle: (200, 240), bed: (55, 65), dryC: 50, dryH: 4, fan: (90, 100), flow: 30, hdt: 55,
      difficulty: 1,
      use: 'Fast printing on Klipper printers at high flow.',
      tips: 'Raise the nozzle temperature as you raise the flow; full fan.'),
  Filament('Silk PLA', 'PLA',
      density: 1.24, nozzle: (200, 230), bed: (55, 65), dryC: 50, dryH: 4, fan: (80, 100), flow: 12, hdt: 55,
      difficulty: 2,
      use: 'Shiny decorative prints and vases.',
      tips: 'Slow down and cut flow ~5% for the best shine; layers are weaker.'),
  Filament('Matte PLA', 'PLA',
      density: 1.30, nozzle: (200, 230), bed: (55, 65), dryC: 50, dryH: 4, fan: (80, 100), flow: 18, hdt: 55,
      difficulty: 1,
      use: 'Models where layer lines should hide.',
      tips: 'Slightly abrasive fillers: brass nozzles wear a little faster.'),
  Filament('PLA-CF', 'PLA',
      density: 1.29, nozzle: (210, 240), bed: (55, 65), abrasive: true, dryC: 55, dryH: 6, fan: (80, 100), flow: 16,
      hdt: 60, difficulty: 2,
      use: 'Stiff, matte parts and jigs.',
      tips: 'Needs a hardened nozzle (0.4 mm or larger). Use 0.6 mm if it clogs.'),
  Filament('Wood PLA', 'PLA',
      density: 1.15, nozzle: (190, 220), bed: (50, 60), abrasive: true, dryC: 50, dryH: 4, fan: (80, 100), flow: 12,
      hdt: 55, difficulty: 2,
      use: 'Wood-look decor that can be sanded and stained.',
      tips: 'Use a 0.6 mm nozzle if it clogs; vary temperature for wood grain.'),
  Filament('Glow PLA', 'PLA',
      density: 1.30, nozzle: (200, 225), bed: (55, 65), abrasive: true, dryC: 50, dryH: 4, fan: (80, 100), flow: 14,
      hdt: 55, difficulty: 2,
      use: 'Glow-in-the-dark prints.',
      tips: 'Very abrasive: a brass nozzle can wear out in a few spools.'),
  Filament('Metal-filled PLA', 'PLA',
      density: 3.0, nozzle: (195, 220), bed: (50, 60), abrasive: true, dryC: 50, dryH: 4, fan: (80, 100), flow: 10,
      hdt: 55, difficulty: 3,
      use: 'Heavy, polishable metal-look parts.',
      tips: 'Hardened nozzle; heavy, so check the spool weight on the CFS.'),
  Filament('PETG', 'PETG',
      density: 1.27, nozzle: (230, 255), bed: (70, 85), dryC: 65, dryH: 4, fan: (30, 60), flow: 18, hdt: 70,
      difficulty: 2,
      use: 'Tough functional parts, outdoor brackets, containers.',
      tips: 'Sticks too well to smooth PEI: use glue stick or the textured plate. Less fan than PLA.'),
  Filament('PCTG', 'PETG',
      density: 1.23, nozzle: (240, 265), bed: (70, 90), dryC: 65, dryH: 5, fan: (30, 60), flow: 16, hdt: 72,
      difficulty: 2,
      use: 'Clearer and tougher than PETG.',
      tips: 'Prints like PETG, a bit hotter.'),
  Filament('PETG-CF', 'PETG',
      density: 1.30, nozzle: (240, 270), bed: (70, 85), abrasive: true, dryC: 65, dryH: 6, fan: (20, 50), flow: 14,
      hdt: 75, difficulty: 2,
      use: 'Stiff, matte functional parts.',
      tips: 'Hardened nozzle. Dry it: wet PETG-CF strings badly.'),
  Filament('ABS', 'ABS',
      density: 1.04, nozzle: (240, 270), bed: (95, 110), chamber: 50, enclosure: true, dryC: 70, dryH: 4,
      fan: (0, 30), flow: 20, hdt: 95, difficulty: 3,
      use: 'Heat-resistant parts, car interiors, things you want to acetone-smooth.',
      tips: 'Enclosure and a warm chamber stop warping. Fumes: ventilate.'),
  Filament('ASA', 'ABS',
      density: 1.07, nozzle: (245, 270), bed: (95, 110), chamber: 50, enclosure: true, dryC: 70, dryH: 4,
      fan: (0, 30), flow: 18, hdt: 95, difficulty: 3,
      use: 'Outdoor parts: UV-stable ABS.',
      tips: 'Like ABS: enclosure, little fan, brim on big parts.'),
  Filament('ABS-GF', 'ABS',
      density: 1.18, nozzle: (250, 275), bed: (95, 110), chamber: 50, enclosure: true, abrasive: true, dryC: 75,
      dryH: 6, fan: (0, 20), flow: 15, hdt: 100, difficulty: 3,
      use: 'Stiff, low-warp ABS parts.',
      tips: 'Hardened nozzle; warps less than plain ABS.'),
  Filament('TPU 95A', 'TPU',
      density: 1.21, nozzle: (215, 240), bed: (30, 60), flexible: true, dryC: 55, dryH: 6, fan: (30, 80), flow: 5,
      hdt: 60, difficulty: 3,
      use: 'Flexible parts: phone cases, gaskets, feet.',
      tips: 'Slow (20–40 mm/s), little or no retraction. Not through the CFS: use the external spool.'),
  Filament('TPU 85A', 'TPU',
      density: 1.18, nozzle: (210, 235), bed: (30, 50), flexible: true, dryC: 55, dryH: 6, fan: (30, 80), flow: 3,
      hdt: 55, difficulty: 4,
      use: 'Soft, rubbery parts.',
      tips: 'Even slower than 95A; a direct drive extruder is a must.'),
  Filament('TPE', 'TPU',
      density: 1.15, nozzle: (210, 230), bed: (30, 50), flexible: true, dryC: 50, dryH: 6, fan: (20, 60), flow: 3,
      hdt: 50, difficulty: 5,
      use: 'Very soft seals and grips.',
      tips: 'Hard to feed; very slow, no retraction.'),
  Filament('Nylon (PA6)', 'PA',
      density: 1.14, nozzle: (250, 280), bed: (70, 100), chamber: 45, enclosure: true, dryC: 80, dryH: 8,
      fan: (0, 30), flow: 12, hdt: 75, difficulty: 4,
      use: 'Tough, wear-resistant gears and hinges.',
      tips: 'Soaks up water in hours: print straight from a dryer. Glue stick on PEI.',
      surfaces: ['Textured PEI + glue', 'Garolite']),
  Filament('PA12', 'PA',
      density: 1.01, nozzle: (250, 280), bed: (70, 100), chamber: 45, enclosure: true, dryC: 80, dryH: 8,
      fan: (0, 30), flow: 12, hdt: 80, difficulty: 3,
      use: 'Nylon that takes up less water and warps less.',
      tips: 'Dry it before every print.', surfaces: ['Textured PEI + glue', 'Garolite']),
  Filament('PA-CF', 'PA',
      density: 1.17, nozzle: (260, 300), bed: (80, 100), chamber: 50, enclosure: true, abrasive: true, dryC: 80,
      dryH: 10, fan: (0, 30), flow: 12, hdt: 150, difficulty: 3,
      use: 'Strong, stiff, heat-resistant engineering parts.',
      tips: 'Hardened nozzle, warm chamber, print dry. Anneal for extra heat resistance.',
      surfaces: ['Textured PEI + glue', 'Garolite']),
  Filament('PA-GF', 'PA',
      density: 1.25, nozzle: (260, 290), bed: (80, 100), chamber: 50, enclosure: true, abrasive: true, dryC: 80,
      dryH: 10, fan: (0, 30), flow: 12, hdt: 140, difficulty: 3,
      use: 'Tough, impact-resistant engineering parts.',
      tips: 'Hardened nozzle; glass fibre wears nozzles faster than carbon.',
      surfaces: ['Textured PEI + glue', 'Garolite']),
  Filament('PC', 'PC',
      density: 1.20, nozzle: (260, 300), bed: (100, 120), chamber: 60, enclosure: true, dryC: 75, dryH: 6,
      fan: (0, 20), flow: 12, hdt: 115, difficulty: 4,
      use: 'Very tough, heat-resistant, clear parts.',
      tips: 'Hot chamber, no drafts, brim. Needs an all-metal hotend.'),
  Filament('PC-ABS', 'PC',
      density: 1.15, nozzle: (255, 280), bed: (95, 115), chamber: 50, enclosure: true, dryC: 75, dryH: 6,
      fan: (0, 20), flow: 14, hdt: 105, difficulty: 3,
      use: 'Tough parts, easier than pure PC.',
      tips: 'Like ABS but hotter.'),
  Filament('PC-CF', 'PC',
      density: 1.22, nozzle: (270, 300), bed: (100, 120), chamber: 60, enclosure: true, abrasive: true, dryC: 80,
      dryH: 8, fan: (0, 20), flow: 10, hdt: 125, difficulty: 4,
      use: 'Stiff, heat-resistant structural parts.',
      tips: 'Hardened nozzle and a hot chamber.'),
  Filament('PP', 'PP',
      density: 0.90, nozzle: (220, 250), bed: (80, 100), enclosure: true, dryC: 55, dryH: 6, fan: (20, 50),
      flow: 10, hdt: 90, difficulty: 5,
      use: 'Chemical-resistant containers, living hinges.',
      tips: 'Sticks to almost nothing: use PP tape or a PP sheet on the bed.',
      surfaces: ['PP tape / PP sheet']),
  Filament('PP-GF', 'PP',
      density: 1.05, nozzle: (230, 260), bed: (80, 100), enclosure: true, abrasive: true, dryC: 60, dryH: 6,
      fan: (20, 50), flow: 10, hdt: 110, difficulty: 4,
      use: 'Stiff, chemical-resistant parts.',
      tips: 'Hardened nozzle; bed adhesion still needs PP tape or glue.',
      surfaces: ['PP tape / PP sheet']),
  Filament('HIPS', 'Support',
      density: 1.04, nozzle: (230, 250), bed: (90, 110), enclosure: true, dryC: 65, dryH: 4, fan: (0, 30),
      flow: 16, hdt: 90, difficulty: 3, soluble: true,
      use: 'Support for ABS (dissolves in limonene).',
      tips: 'Pairs with ABS/ASA; same chamber and bed.'),
  Filament('PVA', 'Support',
      density: 1.23, nozzle: (190, 220), bed: (45, 60), soluble: true, dryC: 55, dryH: 6, fan: (50, 100), flow: 6,
      hdt: 60, difficulty: 4,
      use: 'Water-soluble support for PLA.',
      tips: 'Absorbs water within hours: keep it sealed and dry, and use it only for interfaces.'),
  Filament('BVOH', 'Support',
      density: 1.14, nozzle: (200, 220), bed: (55, 65), soluble: true, dryC: 55, dryH: 6, fan: (50, 100), flow: 6,
      hdt: 60, difficulty: 3,
      use: 'Fast-dissolving support for PLA and PETG.',
      tips: 'Dries out of the bag fast; seal it.'),
  Filament('Support for PLA', 'Support',
      density: 1.24, nozzle: (200, 220), bed: (55, 65), dryC: 50, dryH: 4, fan: (80, 100), flow: 12, hdt: 55,
      difficulty: 2,
      use: 'Break-away interface layers under PLA.',
      tips: 'Use it for support interfaces only; zero top Z distance.'),
  Filament('PVB', 'PVB',
      density: 1.08, nozzle: (200, 220), bed: (60, 75), dryC: 50, dryH: 4, fan: (50, 100), flow: 12, hdt: 60,
      difficulty: 2,
      use: 'Parts you smooth with isopropyl alcohol.',
      tips: 'Prints like PLA; smooth with IPA vapour afterwards.'),
  Filament('PET-CF', 'PET',
      density: 1.32, nozzle: (260, 290), bed: (70, 90), chamber: 40, enclosure: true, abrasive: true, dryC: 80,
      dryH: 8, fan: (0, 30), flow: 10, hdt: 120, difficulty: 3,
      use: 'Stiff, dimensionally stable functional parts.',
      tips: 'Hardened nozzle; must be dry.'),
  Filament('ASA-CF', 'ABS',
      density: 1.12, nozzle: (250, 280), bed: (95, 110), chamber: 50, enclosure: true, abrasive: true, dryC: 75,
      dryH: 6, fan: (0, 20), flow: 14, hdt: 105, difficulty: 3,
      use: 'Stiff outdoor parts that keep their shape.',
      tips: 'Hardened nozzle; like ASA it wants an enclosure.'),
  Filament('PLA Lite / economy', 'PLA',
      density: 1.24, nozzle: (190, 220), bed: (50, 60), dryC: 50, dryH: 4, fan: (80, 100), flow: 18, hdt: 52,
      difficulty: 1,
      use: 'Cheap prototypes and drafts.',
      tips: 'Can be a little more brittle: dry it if it snaps.'),
  Filament('Marble / stone PLA', 'PLA',
      density: 1.30, nozzle: (200, 225), bed: (55, 65), abrasive: true, dryC: 50, dryH: 4, fan: (80, 100), flow: 14,
      hdt: 55, difficulty: 2,
      use: 'Stone-look decor and figures.',
      tips: 'Mildly abrasive specks: a hardened nozzle lasts longer.'),
  Filament('PETG HF (high flow)', 'PETG',
      density: 1.27, nozzle: (240, 270), bed: (70, 85), dryC: 65, dryH: 4, fan: (30, 70), flow: 26, hdt: 70,
      difficulty: 2,
      use: 'PETG at high speed.',
      tips: 'Hotter than plain PETG when printing fast.'),
  Filament('TPU 64D (hard)', 'TPU',
      density: 1.22, nozzle: (220, 245), bed: (30, 60), flexible: true, dryC: 55, dryH: 6, fan: (30, 80), flow: 7,
      hdt: 65, difficulty: 2,
      use: 'Tough, slightly flexible parts: bumpers, gears, hinges.',
      tips: 'Stiffer than 95A, so it feeds more easily; still keep it out of the CFS.'),
  Filament('PPS-CF', 'PPS',
      density: 1.30, nozzle: (300, 330), bed: (100, 120), chamber: 60, enclosure: true, abrasive: true, dryC: 100,
      dryH: 6, fan: (0, 20), flow: 8, hdt: 230, difficulty: 5,
      use: 'Very heat- and chemical-resistant parts.',
      tips: 'Needs a hotend that reaches 320 °C or more; most can\'t.'),
  Filament('LW-PLA (foaming)', 'PLA',
      density: 1.24, nozzle: (200, 260), bed: (50, 60), dryC: 50, dryH: 4, fan: (0, 50), flow: 8, hdt: 55,
      difficulty: 3,
      use: 'Very light RC planes and props: it foams as it prints.',
      tips: 'Hotter = more foam and lighter; cut flow to match (down to ~40% at 250 °C).'),
  Filament('PLA-GF', 'PLA',
      density: 1.35, nozzle: (210, 240), bed: (55, 65), abrasive: true, dryC: 55, dryH: 6, fan: (80, 100), flow: 15,
      hdt: 60, difficulty: 2,
      use: 'Stiff PLA parts with less warping.',
      tips: 'Glass fibre: hardened nozzle.'),
  Filament('Conductive PLA', 'PLA',
      density: 1.25, nozzle: (200, 230), bed: (50, 60), abrasive: true, dryC: 50, dryH: 4, fan: (80, 100), flow: 8,
      hdt: 55, difficulty: 3,
      use: 'Touch sensors and low-current circuits.',
      tips: 'Resistance is high (hundreds of Ω per cm): not for power.'),
  Filament('PCL', 'PCL',
      density: 1.14, nozzle: (80, 130), bed: (20, 40), dryC: 40, dryH: 4, fan: (100, 100), flow: 5, hdt: 50,
      difficulty: 3,
      use: 'Mouldable parts you can reshape in hot water.',
      tips: 'Melts at about 60 °C: lots of cooling, slow.'),
  Filament('PET', 'PET',
      density: 1.34, nozzle: (240, 270), bed: (70, 90), dryC: 65, dryH: 5, fan: (30, 60), flow: 16, hdt: 75,
      difficulty: 2,
      use: 'Tough, food-container-style parts.',
      tips: 'Like PETG but crystallises: slower cooling for clarity.'),
  Filament('CPE', 'PETG',
      density: 1.25, nozzle: (240, 270), bed: (70, 85), dryC: 65, dryH: 4, fan: (30, 60), flow: 16, hdt: 75,
      difficulty: 2,
      use: 'Chemical-resistant PETG relative.',
      tips: 'Prints like PETG, a little hotter.'),
  Filament('POM (Delrin)', 'POM',
      density: 1.41, nozzle: (210, 230), bed: (100, 120), enclosure: true, dryC: 80, dryH: 3, fan: (0, 30), flow: 8,
      hdt: 110, difficulty: 5,
      use: 'Slippery, wear-resistant gears and bushings.',
      tips: 'Almost nothing sticks to it: needs a special bed sheet. Fumes: ventilate well.',
      surfaces: ['POM bed sheet / glue']),
  Filament('PEBA', 'TPU',
      density: 1.01, nozzle: (220, 250), bed: (40, 60), flexible: true, dryC: 60, dryH: 6, fan: (30, 80), flow: 6,
      hdt: 60, difficulty: 3,
      use: 'Bouncy, very light flexible parts (shoe soles, padding).',
      tips: 'Feeds better than soft TPU; still keep it out of the CFS.'),
];

String _key(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9+]'), '');

/// The material whose name best matches [text] ("PLA-CF", "petg",
/// "Generic ABS @K2"): the longest name found in it, or null.
Filament? findMaterial(String? text) {
  final t = _key(text ?? '');
  if (t.isEmpty) return null;
  Filament? best;
  var bestLen = 0;
  for (final m in materials) {
    for (final alias in [m.name, m.name.split(' ').first, m.name.split('/').first]) {
      final k = _key(alias);
      if (k.isNotEmpty && t.contains(k) && k.length > bestLen) {
        best = m;
        bestLen = k.length;
      }
    }
  }
  return best;
}

/// Materials matching a search ([query] in name, family or use) and the
/// filters. Empty query and no filters: all of them.
const _materialSynonyms = {
  'heat resistant': 'heat',
  'high temp': 'heat',
  'high temperature': 'heat',
  'temperature': 'heat',
  'carbon fiber': 'cf',
  'carbon fibre': 'cf',
  'fiber': 'cf',
  'fibre': 'cf',
  'food safe': 'food',
  'transparent': 'clear',
  'translucent': 'clear',
  'beginner': 'pla',
  'easy': 'pla',
};

List<Filament> searchMaterials(String query,
    {bool? enclosure, bool? abrasive, bool? flexible, bool? soluble, int? maxDifficulty}) {
  final raw = query.trim().toLowerCase();
  final q = _materialSynonyms[raw] ?? raw;
  return [
    for (final m in materials)
      if ((q.isEmpty ||
              m.name.toLowerCase().contains(q) ||
              m.family.toLowerCase().contains(q) ||
              m.use.toLowerCase().contains(q)) &&
          (enclosure == null || m.enclosure == enclosure) &&
          (abrasive == null || m.abrasive == abrasive) &&
          (flexible == null || m.flexible == flexible) &&
          (soluble == null || m.soluble == soluble) &&
          (maxDifficulty == null || m.difficulty <= maxDifficulty))
        m,
  ];
}

/// Plain-language warnings for printing [m] on a printer with these parts.
List<String> materialChecks(Filament m,
        {required bool enclosed,
        required bool hardenedNozzle,
        required bool cfs,
        int maxNozzle = 300,
        int maxBed = 110}) =>
    [
      if (m.enclosure && !enclosed) '${m.name} warps on an open printer: print it in an enclosure.',
      if (!m.enclosure && enclosed && m.family == 'PLA')
        'Leave the lid or door open for ${m.name}, or the hotend can heat-creep and clog.',
      if (m.abrasive && !hardenedNozzle) '${m.name} wears out brass nozzles: fit a hardened steel nozzle first.',
      if (m.flexible && cfs) '${m.name} is too soft for the CFS: load it from the external spool holder.',
      if (m.nozzle.$1 > maxNozzle)
        '${m.name} needs at least ${m.nozzle.$1} °C, more than this hotend reaches ($maxNozzle °C).',
      if (m.bed.$1 > maxBed) '${m.name} needs a ${m.bed.$1} °C bed, more than this bed reaches ($maxBed °C).',
      if (m.dryH >= 8) '${m.name} takes up water fast: dry it (${m.dryC} °C, ${m.dryH} h) and print from a dry box.',
    ];

/// Two materials side by side: (property, a, b) rows.
List<(String, String, String)> compareMaterials(Filament a, Filament b) {
  String r((int, int) v, String u) => '${v.$1}–${v.$2} $u';
  String yes(bool v) => v ? 'Yes' : 'No';
  return [
    ('Nozzle', r(a.nozzle, '°C'), r(b.nozzle, '°C')),
    ('Bed', r(a.bed, '°C'), r(b.bed, '°C')),
    ('Chamber', a.chamber == 0 ? '—' : '${a.chamber} °C', b.chamber == 0 ? '—' : '${b.chamber} °C'),
    ('Part fan', r(a.fan, '%'), r(b.fan, '%')),
    ('Density', '${a.density} g/cm³', '${b.density} g/cm³'),
    ('Max flow', '~${a.flow.round()} mm³/s', '~${b.flow.round()} mm³/s'),
    ('Softens at', '~${a.hdt} °C', '~${b.hdt} °C'),
    ('Dry', '${a.dryC} °C · ${a.dryH} h', '${b.dryC} °C · ${b.dryH} h'),
    ('Enclosure', yes(a.enclosure), yes(b.enclosure)),
    ('Hardened nozzle', yes(a.abrasive), yes(b.abrasive)),
    ('Flexible', yes(a.flexible), yes(b.flexible)),
    ('Soluble', yes(a.soluble), yes(b.soluble)),
    ('Difficulty', '${a.difficulty}/5', '${b.difficulty}/5'),
  ];
}

/// The settings to start [m] with, as copyable text.
String materialSummary(Filament m) => [
      '${m.name}: nozzle ${m.nozzle.$1}–${m.nozzle.$2} °C (start ${m.nozzleMid}), '
          'bed ${m.bed.$1}–${m.bed.$2} °C (start ${m.bedMid})',
      if (m.chamber > 0) 'chamber ${m.chamber} °C',
      'fan ${m.fan.$1}–${m.fan.$2}%',
      'dry ${m.dryC} °C for ${m.dryH} h',
      if (m.abrasive) 'hardened nozzle',
    ].join(', ');

/// Metres of 1.75 mm (or [diameter]) filament in [grams] of [m].
double metresOf(Filament m, double grams, {double diameter = 1.75}) =>
    grams / (m.density * 3.141592653589793 * (diameter / 20) * (diameter / 20) * 100);

// ponytail: a judgement list, not a lab result: UV-stable or weather-proof enough for outdoor parts.
const _outdoor = {'ASA', 'ASA-CF', 'PETG', 'PCTG', 'PETG-CF', 'PC', 'PC-CF', 'PC-ABS', 'PA12', 'PP', 'PP-GF', 'PET', 'PET-CF', 'CPE'};

/// Materials that suit a part, easiest first: softening point at least
/// [heat] °C + 10, [outdoor] use, [flexible] or not, printable without an
/// enclosure unless [enclosed], and no harder than [maxDifficulty].
List<Filament> chooseMaterials(
        {double heat = 0, bool outdoor = false, bool flexible = false, bool enclosed = true, int maxDifficulty = 5}) =>
    [
      for (final m in materials)
        if (m.hdt >= heat + 10 &&
            (!outdoor || _outdoor.contains(m.name)) &&
            m.flexible == flexible &&
            (enclosed || !m.enclosure) &&
            m.difficulty <= maxDifficulty &&
            m.family != 'Support')
          m,
    ]..sort((a, b) => a.difficulty != b.difficulty ? a.difficulty.compareTo(b.difficulty) : b.hdt.compareTo(a.hdt));

/// Ways to order the materials list: (key, label).
const materialSorts = [
  ('', 'Catalogue order'),
  ('easy', 'Easiest first'),
  ('heat', 'Most heat resistant'),
  ('cool', 'Lowest nozzle temperature'),
  ('light', 'Lightest (most metres per kg)'),
];

/// [list] ordered by [key] (see [materialSorts]); stable, so ties keep the
/// catalogue order.
List<Filament> sortMaterials(List<Filament> list, String key) {
  final out = [...list];
  final Comparable Function(Filament)? by = switch (key) {
    'easy' => (m) => m.difficulty,
    'heat' => (m) => -m.hdt,
    'cool' => (m) => m.nozzle.$1,
    'light' => (m) => m.density,
    _ => null,
  };
  if (by == null) return out;
  final pos = {for (final (i, m) in list.indexed) m: i};
  out.sort((a, b) {
    final c = by(a).compareTo(by(b));
    return c != 0 ? c : pos[a]!.compareTo(pos[b]!);
  });
  return out;
}

/// Your Workshop material notes ({m: brand/material, t: note}) that are
/// about [m]: its name as a whole word ("eSun PETG" is PETG, not PETG-CF).
List<Map<String, dynamic>> notesAbout(Filament m, List<Map<String, dynamic>> notes) {
  final word = RegExp('(^|[^A-Z0-9-])${RegExp.escape(m.name.toUpperCase())}(\$|[^A-Z0-9-])');
  return [for (final n in notes) if (word.hasMatch('${n['m']}'.toUpperCase())) n];
}
