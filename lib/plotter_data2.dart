// Round-2 content for the plotter editor, spliced into the lists in
// plotter_data.dart (kPapers, kPenPresets, kTemplates, kSnippets,
// kDateFormats, kGuides) plus the mail-merge sample lists. ASCII only.
part of 'plotter_data.dart';

const _papers2 = <PaperPreset>[
  PaperPreset('A9', 'ISO', 37, 52),
  PaperPreset('A10', 'ISO', 26, 37),
  PaperPreset('B9', 'ISO', 44, 62),
  PaperPreset('JIS B5', 'ISO', 182, 257),
  PaperPreset('JIS B6', 'ISO', 128, 182),
  PaperPreset('JIS B7', 'ISO', 91, 128),
  PaperPreset('C8 envelope', 'Envelopes', 57, 81),
  PaperPreset('C7/6 envelope', 'Envelopes', 81, 162),
  PaperPreset('#9 envelope', 'Envelopes', 98, 225),
  PaperPreset('A6 envelope', 'Envelopes', 121, 165),
  PaperPreset('A8 envelope', 'Envelopes', 140, 206),
  PaperPreset('A9 envelope', 'Envelopes', 146, 222),
  PaperPreset('Square envelope 155', 'Envelopes', 155, 155),
  PaperPreset('Square envelope 6.5 in', 'Envelopes', 165, 165),
  PaperPreset('Executive', 'US', 184, 267),
  PaperPreset('Government letter', 'US', 203, 267),
  PaperPreset('Junior legal', 'US', 127, 203),
  PaperPreset('Photo 6x8', 'Cards', 152, 203),
  PaperPreset('Photo 8x10', 'Cards', 203, 254),
  PaperPreset('Rack card / DL flyer', 'Cards', 99, 210),
  PaperPreset('Artist trading card', 'Small', 64, 89),
  PaperPreset('Name badge 3x4 in', 'Small', 76, 102),
  PaperPreset('Matchbox label', 'Small', 36, 53),
  PaperPreset('Luggage tag', 'Small', 60, 120),
  PaperPreset('Bookmark 40x180', 'Small', 40, 180),
  PaperPreset('Label 99.1x38.1', 'Small', 38.1, 99.1),
  PaperPreset('Label 99.1x67.7', 'Small', 67.7, 99.1),
  PaperPreset('Label 45.7x21.2', 'Small', 21.2, 45.7),
  PaperPreset('Half-sheet label 199.6x143.5', 'Small', 143.5, 199.6),
  PaperPreset('Round label 40', 'Small', 40, 40),
  PaperPreset('Round label 64', 'Small', 64, 64),
  PaperPreset('Sticky note 76x127', 'Small', 76, 127),
  PaperPreset('Sticky note 102x152', 'Small', 102, 152),
  PaperPreset('Sticky note 51x76', 'Small', 51, 76),
  PaperPreset('Square 80', 'Square', 80, 80),
  PaperPreset('Square 140', 'Square', 140, 140),
  PaperPreset('Square 180', 'Square', 180, 180),
  PaperPreset('Square 8 in', 'Square', 203, 203),
  PaperPreset('Field notes page', 'Notebooks', 89, 140),
  PaperPreset('A5 notebook page', 'Notebooks', 145, 210),
  PaperPreset('Large notebook page', 'Notebooks', 130, 210),
  PaperPreset('B6 slim notebook', 'Notebooks', 110, 190),
];

const _pens2 = <PenSpec>[
  PenSpec('Pilot G2 0.5 Black', 0xFF1B1B1F, 0.5, 'Gel, fine'),
  PenSpec('Pilot G2 0.5 Blue', 0xFF1E50D8, 0.5, 'Gel, fine'),
  PenSpec('Pilot G2 1.0 Black', 0xFF1B1B1F, 1.0, 'Gel, bold'),
  PenSpec('Pilot Juice 0.5 Black', 0xFF1B1B1F, 0.5, 'Gel'),
  PenSpec('Pilot Juice 0.5 Orange', 0xFFF57C00, 0.5, 'Gel'),
  PenSpec('Pilot Juice 0.5 Pink', 0xFFEC407A, 0.5, 'Gel'),
  PenSpec('Pilot Juice 0.5 Brown', 0xFF795548, 0.5, 'Gel'),
  PenSpec('Pilot Hi-Tec-C 0.3 Black', 0xFF151518, 0.3, 'Needle-tip gel; slow down for even lines'),
  PenSpec('Pilot Hi-Tec-C 0.3 Blue', 0xFF1E3FB8, 0.3, 'Needle-tip gel'),
  PenSpec('Pilot V Razor Point Black', 0xFF111111, 0.3, 'Marker pen, very fine'),
  PenSpec('Uni-ball One 0.5 Black', 0xFF111111, 0.5, 'Gel, deep black'),
  PenSpec('Uni-ball One 0.5 Blue', 0xFF1A3FB4, 0.5, 'Gel'),
  PenSpec('Uni-ball One 0.5 Red', 0xFFD32F2F, 0.5, 'Gel'),
  PenSpec('Uni Emott 0.4 Black', 0xFF1B1B1F, 0.4, 'Fineliner'),
  PenSpec('Uni Emott 0.4 Teal', 0xFF00897B, 0.4, 'Fineliner'),
  PenSpec('Uni Posca PC-3M White', 0xFFF7F7F7, 0.9, 'Paint marker for dark card'),
  PenSpec('Uni Posca PC-3M Gold', 0xFFC9A227, 0.9, 'Paint marker'),
  PenSpec('Uni Posca PC-3M Silver', 0xFFB0B4BA, 0.9, 'Paint marker'),
  PenSpec('Uni Posca PC-3M Red', 0xFFD32F2F, 0.9, 'Paint marker'),
  PenSpec('Uni Posca PC-3M Blue', 0xFF1E5BC6, 0.9, 'Paint marker'),
  PenSpec('Sakura Gelly Roll 10 Black', 0xFF111111, 0.5, 'Gel'),
  PenSpec('Sakura Gelly Roll Moonlight Green', 0xFF76FF03, 0.5, 'Bright gel, for dark paper'),
  PenSpec('Sakura Pigma Micron PN Black', 0xFF111111, 0.4, 'Plastic nib, tough'),
  PenSpec('Sakura Pigma Graphic 1 Black', 0xFF111111, 1.0, 'Bold archival line'),
  PenSpec('Staedtler pigment liner 0.05', 0xFF111111, 0.05, 'Hair line; very slow for best results'),
  PenSpec('Staedtler pigment liner 0.1', 0xFF111111, 0.1, 'Fineliner'),
  PenSpec('Staedtler pigment liner 0.3', 0xFF111111, 0.3, 'Fineliner'),
  PenSpec('Staedtler pigment liner 0.5', 0xFF111111, 0.5, 'Fineliner'),
  PenSpec('Staedtler pigment liner 0.7', 0xFF111111, 0.7, 'Fineliner'),
  PenSpec('Rotring Tikky Graphic 0.2', 0xFF111111, 0.2, 'Fineliner'),
  PenSpec('Rotring Tikky Graphic 0.5', 0xFF111111, 0.5, 'Fineliner'),
  PenSpec('Rotring Isograph 0.25', 0xFF111111, 0.25, 'Technical pen; keep it vertical, slow speed'),
  PenSpec('Rotring Isograph 0.35', 0xFF111111, 0.35, 'Technical pen; keep it vertical, slow speed'),
  PenSpec('Paper Mate Flair Black', 0xFF1B1B1F, 0.7, 'Felt tip'),
  PenSpec('Paper Mate Flair Blue', 0xFF1E4FC4, 0.7, 'Felt tip'),
  PenSpec('Paper Mate Flair Red', 0xFFD32F2F, 0.7, 'Felt tip'),
  PenSpec('Paper Mate Flair Green', 0xFF2E7D32, 0.7, 'Felt tip'),
  PenSpec('Paper Mate Flair Purple', 0xFF6A1B9A, 0.7, 'Felt tip'),
  PenSpec('Paper Mate InkJoy 0.7 Black', 0xFF1B1B1F, 0.7, 'Ballpoint, smooth'),
  PenSpec('Paper Mate InkJoy 0.7 Blue', 0xFF1E4FC4, 0.7, 'Ballpoint, smooth'),
  PenSpec('Platinum Preppy 0.3 Black', 0xFF1B1B1F, 0.3, 'Fountain pen; slow and keep it inked'),
  PenSpec('Fountain pen, fine nib, blue ink', 0xFF1A3A9A, 0.5, 'Line follows the nib angle; slow speed'),
  PenSpec('Edding 1800 0.25 Black', 0xFF111111, 0.25, 'Fineliner'),
  PenSpec('Edding 55 Black', 0xFF111111, 0.3, 'Fineliner'),
  PenSpec('BIC 4-colour Black', 0xFF26262B, 0.4, 'Ballpoint; press a bit harder'),
  PenSpec('BIC 4-colour Green', 0xFF2E7D32, 0.4, 'Ballpoint'),
  PenSpec('Muji Gel 0.38 Blue', 0xFF1E4BD2, 0.38, 'Gel, fine'),
  PenSpec('Zebra Mildliner Grey', 0xFF9E9E9E, 3.0, 'Soft highlighter; for fills'),
  PenSpec('Zebra Mildliner Blue', 0xFF90CAF9, 3.0, 'Soft highlighter; for fills'),
  PenSpec('Stabilo Boss Pink', 0xFFFF80AB, 4.0, 'Highlighter; for fills'),
  PenSpec('Coloured pencil Red', 0xFFE57373, 0.7, 'Light, waxy lines; press harder'),
  PenSpec('Coloured pencil Blue', 0xFF64B5F6, 0.7, 'Light, waxy lines; press harder'),
  PenSpec('White gel pen 0.8', 0xFFF5F5F5, 0.8, 'For black card'),
];

const _dateFormats2 = <String>[
  'd/M/yy',
  'dd.MM.yyyy',
  'yyyy/MM/dd',
  'EEEE, d MMMM yyyy',
  'MMM yyyy',
  'd MMMM',
  'MMMM d',
  'MMM d, yyyy',
  'dd MMM yy',
  'H:mm',
  'h:mm',
  'HH:mm, d MMM',
  'EEEE h:mm a',
  'yyyy-MM-dd HH:mm',
  'Week w, yyyy',
];

const _guides2 = <Guide>[
  Guide('Ruled, 1/4 in', 'ruled', 6.35),
  Guide('Ruled, 7 mm', 'ruled', 7),
  Guide('Ruled, 9 mm', 'ruled', 9),
  Guide('Ruled, 11 mm', 'ruled', 11),
  Guide('Ruled, 16 mm (big writing)', 'ruled', 16),
  Guide('Ruled with 20 mm margin', 'ruled', 8, 20),
  Guide('Ruled with 25 mm margin', 'ruled', 7.1, 25),
  Guide('Ruled with 40 mm margin', 'ruled', 8, 40),
  Guide('Graph, 1 mm', 'grid', 1),
  Guide('Graph, 3 mm', 'grid', 3),
  Guide('Graph, 4 mm', 'grid', 4),
  Guide('Graph, 8 mm', 'grid', 8),
  Guide('Graph, 1/2 in', 'grid', 12.7),
  Guide('Graph, 15 mm', 'grid', 15),
  Guide('Graph, 20 mm', 'grid', 20),
  Guide('Dot grid, 3 mm', 'dots', 3),
  Guide('Dot grid, 4 mm', 'dots', 4),
  Guide('Dot grid, 1/4 in', 'dots', 6.35),
  Guide('Dot grid, 8 mm', 'dots', 8),
  Guide('Isometric, 3 mm', 'iso', 3),
  Guide('Isometric, 8 mm', 'iso', 8),
  Guide('Isometric, 15 mm', 'iso', 15),
  Guide('Isometric, 20 mm', 'iso', 20),
  Guide('Handwriting, 2 mm x-height', 'calli', 2),
  Guide('Handwriting, 2.5 mm x-height', 'calli', 2.5),
  Guide('Handwriting, 6 mm x-height', 'calli', 6),
  Guide('Handwriting, 8 mm x-height', 'calli', 8),
  Guide('Handwriting, 10 mm x-height', 'calli', 10),
  Guide('Music staves, small', 'staff', 1.5, 16),
  Guide('Music staves, large', 'staff', 2.5, 24),
  Guide('Music staves, beginner', 'staff', 3, 28),
  Guide('Four columns', 'cols', 4),
  Guide('Five columns', 'cols', 5),
  Guide('Six columns', 'cols', 6),
  Guide('Label sheet 2 x 4', 'labels', 2, 4),
  Guide('Label sheet 2 x 6', 'labels', 2, 6),
  Guide('Label sheet 2 x 10', 'labels', 2, 10),
  Guide('Label sheet 3 x 10', 'labels', 3, 10),
  Guide('Label sheet 4 x 6', 'labels', 4, 6),
  Guide('Label sheet 3 x 4', 'labels', 3, 4),
  Guide('Label sheet 3 x 3', 'labels', 3, 3),
  Guide('Label sheet 2 x 3', 'labels', 2, 3),
  Guide('Label sheet 5 x 13', 'labels', 5, 13),
  Guide('Label sheet 4 x 4', 'labels', 4, 4),
  Guide('Strips 1 x 10', 'labels', 1, 10),
  Guide('Strips 1 x 4', 'labels', 1, 4),
  Guide('Letter fold, first crease (99 mm)', 'fold', 99),
  Guide('Letter fold, second crease (198 mm)', 'fold', 198),
  Guide('Half fold (A5 landscape halves)', 'fold', 148.5),
];

/// Ready-made rows for mail merge (one name per line), e.g. one copy per month.
final kMergeSamples = <String, List<String>>{
  'Months': kMonths,
  'Days of the week': kWeekdays,
  'Weekdays (Sunday first)': ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'],
  'School days (Sun-Thu)': ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday'],
  'Letters A to Z': [
    'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', //
    'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
  ],
  'Numbers 1 to 10': ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10'],
  'Numbers 1 to 20': [
    '1', '2', '3', '4', '5', '6', '7', '8', '9', '10', //
    '11', '12', '13', '14', '15', '16', '17', '18', '19', '20',
  ],
  'Numbers 1 to 31 (days)': [for (var i = 1; i <= 31; i++) '$i'],
  'Table numbers 1 to 12': [for (var i = 1; i <= 12; i++) 'Table $i'],
  'Seats A1 to A10': [for (var i = 1; i <= 10; i++) 'A$i'],
  'Raffle 001 to 050': [for (var i = 1; i <= 50; i++) i.toString().padLeft(3, '0')],
  'Weeks 1 to 52': [for (var i = 1; i <= 52; i++) 'Week $i'],
  'Quarters': ['Q1', 'Q2', 'Q3', 'Q4'],
  'Terms': ['Term 1', 'Term 2', 'Term 3'],
  'Seasons': ['Spring', 'Summer', 'Autumn', 'Winter'],
  'Colours': ['Red', 'Orange', 'Yellow', 'Green', 'Blue', 'Purple', 'Pink', 'Brown', 'Black', 'White'],
  'Planets': ['Mercury', 'Venus', 'Earth', 'Mars', 'Jupiter', 'Saturn', 'Uranus', 'Neptune'],
  'Continents': ['Africa', 'Antarctica', 'Asia', 'Australia', 'Europe', 'North America', 'South America'],
  'Rooms': ['Kitchen', 'Living room', 'Bedroom', 'Bathroom', 'Office', 'Hallway', 'Garage'],
  'Pantry jars': ['Flour', 'Sugar', 'Rice', 'Pasta', 'Oats', 'Lentils', 'Coffee', 'Tea', 'Salt', 'Cocoa'],
  'Spices': ['Cumin', 'Coriander', 'Turmeric', 'Paprika', 'Cinnamon', 'Cardamom', 'Ginger', 'Chilli', 'Oregano'],
  'Subjects': ['Maths', 'English', 'Science', 'Arabic', 'History', 'Geography', 'Art', 'Music', 'PE', 'Computing'],
  'Times tables 1 to 12': [for (var i = 1; i <= 12; i++) '$i times table'],
  'Shapes': ['Circle', 'Square', 'Triangle', 'Rectangle', 'Pentagon', 'Hexagon', 'Octagon', 'Star'],
  'Emirates': ['Abu Dhabi', 'Dubai', 'Sharjah', 'Ajman', 'Umm Al Quwain', 'Ras Al Khaimah', 'Fujairah'],
  'GCC countries': ['UAE', 'Saudi Arabia', 'Qatar', 'Kuwait', 'Bahrain', 'Oman'],
  'Hijri months': [
    'Muharram', 'Safar', 'Rabi al-Awwal', 'Rabi al-Thani', 'Jumada al-Awwal', 'Jumada al-Thani', //
    'Rajab', 'Shaban', 'Ramadan', 'Shawwal', 'Dhu al-Qadah', 'Dhu al-Hijjah',
  ],
  'Ramadan days 1 to 30': [for (var i = 1; i <= 30; i++) 'Ramadan day $i'],
  'Chores': ['Make the bed', 'Tidy up', 'Set the table', 'Feed the pet', 'Water the plants', 'Take out the bin'],
  'Gift tags: family': ['Mum', 'Dad', 'Grandma', 'Grandpa', 'Auntie', 'Uncle', 'Sister', 'Brother'],
  'Place cards: guests 1 to 8': [for (var i = 1; i <= 8; i++) 'Guest $i'],
  'Teams': ['Red team', 'Blue team', 'Green team', 'Yellow team'],
  'Houses': ['Falcons', 'Oryx', 'Gazelles', 'Camels'],
  'Hours 7 to 18': [for (var i = 7; i <= 18; i++) '${i.toString().padLeft(2, '0')}:00'],
  'Floors': ['Ground floor', 'First floor', 'Second floor', 'Third floor', 'Roof'],
  'Storage boxes 1 to 20': [for (var i = 1; i <= 20; i++) 'Box $i'],
  'Weekly meals': ['Breakfast', 'Lunch', 'Dinner', 'Snacks'],
  'Years 2026 to 2030': ['2026', '2027', '2028', '2029', '2030'],
  'Grades 1 to 12': [for (var i = 1; i <= 12; i++) 'Grade $i'],
  'Lesson periods 1 to 8': [for (var i = 1; i <= 8; i++) 'Period $i'],
  ..._mergeSamples3, // round 3
};

// --- Templates, written by hand ------------------------------------------------------

const _handTemplates2 = <PlotTemplate>[
  // Kitchen
  PlotTemplate('Recipe page', 'Kitchen', [
    TBox(20, 15, 10, 'script', 'Recipe'),
    TBox(20, 40, 6, 'neat', 'Serves:          Time:\n\nIngredients\n\n\n\n\n\nMethod\n1.\n2.\n3.\n4.\n5.'),
  ]),
  PlotTemplate('Weekly shopping list by aisle', 'Kitchen', [
    TBox(20, 15, 9, 'bold', 'Shopping'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Fruit and veg\n[ ]\n[ ]\n\nDairy\n[ ]\n[ ]\n\nBakery\n[ ]\n\nPantry\n[ ]\n[ ]\n\nFrozen\n[ ]\n\nHousehold\n[ ]',
    ),
  ]),
  PlotTemplate('Pantry inventory', 'Kitchen', [
    TBox(20, 15, 9, 'bold', 'Pantry'),
    TBox(20, 35, 6, 'neat', 'Item                    Have    Need\n\n\n\n\n\n\n\n\n'),
  ]),
  PlotTemplate('Freezer log', 'Kitchen', [
    TBox(20, 15, 9, 'bold', 'Freezer'),
    TBox(20, 35, 6, 'neat', 'Food                  Frozen on      Use by'),
  ]),
  PlotTemplate('Baking conversions', 'Kitchen', [
    TBox(20, 15, 9, 'bold', 'Baking conversions'),
    TBox(
      20,
      35,
      6,
      'neat',
      '1 cup flour = 120 g\n1 cup sugar = 200 g\n1 cup butter = 225 g\n1 tbsp = 15 ml\n1 tsp = 5 ml\n180 C = 350 F = gas 4\n200 C = 400 F = gas 6',
    ),
  ]),
  PlotTemplate('Dinner party menu', 'Kitchen', [
    TBox(55, 40, 12, 'script', 'Menu'),
    TBox(40, 80, 7, 'serif', 'To start\n\n\nMain course\n\n\nDessert\n\n\nTo drink'),
  ]),
  PlotTemplate('Lunchbox note', 'Kitchen', [
    TBox(20, 20, 9, 'hand', 'Have a great day!'),
    TBox(20, 40, 6, 'hand', 'Eat your fruit :)\nLove, {name}'),
  ]),
  PlotTemplate('Meal ideas list', 'Kitchen', [
    TBox(20, 15, 9, 'bold', 'Meal ideas'),
    TBox(20, 35, 6, 'neat', 'Quick:\n\n\nFor guests:\n\n\nFor the weekend:\n\n\nKids like:'),
  ]),
  // Home
  PlotTemplate('Cleaning schedule', 'Home', [
    TBox(20, 15, 9, 'bold', 'Cleaning'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Daily\n[ ] Dishes\n[ ] Wipe counters\n\nWeekly\n[ ] Floors\n[ ] Bathrooms\n[ ] Bedding\n\nMonthly\n[ ] Windows\n[ ] Fridge',
    ),
  ]),
  PlotTemplate('Home maintenance log', 'Home', [
    TBox(20, 15, 9, 'bold', 'Home maintenance'),
    TBox(20, 35, 6, 'neat', 'Date        Job                         Who        Cost'),
  ]),
  PlotTemplate('Emergency contacts', 'Home', [
    TBox(20, 15, 9, 'bold', 'Emergency contacts'),
    TBox(20, 35, 7, 'neat', 'Police:\nAmbulance:\nFire:\nDoctor:\nNeighbour:\nFamily:\nAddress:'),
  ]),
  PlotTemplate('House rules', 'Home', [
    TBox(30, 20, 11, 'script', 'House Rules'),
    TBox(
      30,
      55,
      7,
      'hand',
      'Be kind\nSay please and thank you\nTidy up after yourself\nShoes by the door\nLaugh a lot',
    ),
  ]),
  PlotTemplate('Babysitter notes', 'Home', [
    TBox(20, 15, 9, 'bold', 'For the babysitter'),
    TBox(20, 35, 6, 'neat', 'We are at:\nPhone:\nBack by:\n\nBedtime:\nSnacks:\nAllergies:\nNotes:'),
  ]),
  PlotTemplate('Guest welcome note', 'Home', [
    TBox(30, 30, 11, 'script', 'Welcome!'),
    TBox(30, 60, 6, 'hand', 'Wi-Fi:\nPassword:\nTowels are in:\nHelp yourself to tea and coffee.'),
  ]),
  PlotTemplate('Plant care card', 'Home', [
    TBox(20, 20, 8, 'bold', 'Plant care'),
    TBox(20, 38, 6, 'neat', 'Name:\nWater:\nLight:\nFeed:\nRepotted:'),
  ]),
  PlotTemplate('Pet care card', 'Home', [
    TBox(20, 20, 8, 'bold', 'Pet care'),
    TBox(20, 38, 6, 'neat', 'Name:\nFood:\nTimes a day:\nWalks:\nVet:\nNotes:'),
  ]),
  // Office
  PlotTemplate('Meeting notes', 'Office', [
    TBox(20, 15, 9, 'bold', 'Meeting notes'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Date:          Time:\nPeople:\n\nAgenda\n1.\n2.\n3.\n\nNotes\n\n\n\nActions          Who          By when',
    ),
  ]),
  PlotTemplate('Phone message', 'Office', [
    TBox(20, 15, 9, 'bold', 'While you were out'),
    TBox(20, 35, 6, 'neat', 'For:\nFrom:\nPhone:\nTime:\n[ ] Please call back  [ ] Will call again\nMessage:'),
  ]),
  PlotTemplate('Project plan', 'Office', [
    TBox(20, 15, 9, 'bold', 'Project'),
    TBox(20, 35, 6, 'neat', 'Goal:\n\nDeadline:\n\nSteps\n[ ]\n[ ]\n[ ]\n[ ]\n\nRisks:\n\nDone when:'),
  ]),
  PlotTemplate('Fax / cover sheet', 'Office', [
    TBox(20, 15, 10, 'bold', 'Cover sheet'),
    TBox(20, 40, 7, 'neat', 'To:\nFrom:\nDate:\nPages:\nRe:\n\nMessage:'),
  ]),
  PlotTemplate('Invoice outline', 'Office', [
    TBox(20, 15, 10, 'bold', 'INVOICE'),
    TBox(20, 40, 6, 'neat', 'Invoice no:\nDate:\nTo:\n\nItem                           Qty      Price\n\n\n\n\nTotal:'),
  ]),
  PlotTemplate('Receipt outline', 'Office', [
    TBox(20, 15, 10, 'bold', 'RECEIPT'),
    TBox(20, 40, 6, 'neat', 'Received from:\nThe sum of:\nFor:\nDate:\nSigned:'),
  ]),
  PlotTemplate('Time sheet', 'Office', [
    TBox(20, 15, 9, 'bold', 'Time sheet'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Name:          Week of:\n\nDay        In        Out        Hours\nMon\nTue\nWed\nThu\nFri\n\nTotal:',
    ),
  ]),
  PlotTemplate('Desk name plate', 'Office', [
    TBox(30, 40, 14, 'serif', '{name}'),
    TBox(30, 65, 7, 'neat', 'Job title'),
  ]),
  // School
  PlotTemplate('Hall pass', 'School', [
    TBox(20, 20, 10, 'bold', 'HALL PASS'),
    TBox(20, 40, 6, 'neat', 'Name:\nFrom room:\nTo:\nTime out:\nTeacher:'),
  ]),
  PlotTemplate('Exit ticket', 'School', [
    TBox(20, 15, 9, 'bold', 'Exit ticket'),
    TBox(20, 35, 6, 'neat', 'Name:\n\nOne thing I learned:\n\n\nOne question I have:\n\n\nHow I feel (1-5):'),
  ]),
  PlotTemplate('KWL chart', 'School', [
    TBox(20, 15, 9, 'bold', 'KWL'),
    TBox(20, 35, 6, 'neat', 'What I Know\n\n\n\n\nWhat I Want to know\n\n\n\n\nWhat I Learned'),
  ]),
  PlotTemplate('Book review', 'School', [
    TBox(20, 15, 9, 'bold', 'Book review'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Title:\nAuthor:\nStars: * * * * *\n\nWhat happens:\n\n\n\nBest part:\n\n\nI would recommend it to:',
    ),
  ]),
  PlotTemplate('Science experiment', 'School', [
    TBox(20, 15, 9, 'bold', 'Experiment'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Question:\n\nPrediction:\n\nEquipment:\n\nMethod:\n1.\n2.\n3.\n\nResults:\n\n\nConclusion:',
    ),
  ]),
  PlotTemplate('Word of the day', 'School', [
    TBox(20, 15, 9, 'bold', 'Word of the day'),
    TBox(20, 35, 7, 'neat', 'Word:\n\nMeaning:\n\nIn a sentence:\n\nSynonyms:\nOpposite:'),
  ]),
  PlotTemplate('Reading comprehension', 'School', [
    TBox(20, 15, 9, 'bold', 'Reading questions'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Who are the characters?\n\n\nWhere does it happen?\n\n\nWhat is the problem?\n\n\nHow is it solved?\n\n\nWhat did you think?',
    ),
  ]),
  PlotTemplate('Student of the week', 'School', [
    TBox(30, 30, 11, 'script', 'Student of the Week'),
    TBox(30, 70, 9, 'neat', '{name}'),
    TBox(30, 100, 6, 'hand', 'For:\n\nSigned:'),
  ]),
  PlotTemplate('Parent note', 'School', [
    TBox(20, 15, 9, 'bold', 'Note home'),
    TBox(20, 35, 6, 'hand', 'Dear parents of {name},\n\n\n\n\nThank you,\n'),
  ]),
  PlotTemplate('Lesson plan', 'School', [
    TBox(20, 15, 9, 'bold', 'Lesson plan'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Subject:        Class:        Date:\n\nObjective:\n\nStarter:\n\nMain:\n\n\nPlenary:\n\nResources:\nHomework:',
    ),
  ]),
  PlotTemplate('Seating plan', 'School', [TBox(20, 15, 9, 'bold', 'Seating plan'), TBox(80, 30, 6, 'neat', 'Front')]),
  PlotTemplate('Quiz answer sheet', 'School', [
    TBox(20, 15, 9, 'bold', 'Quiz answers'),
    TBox(20, 35, 6, 'neat', 'Team:\n\n1.\n2.\n3.\n4.\n5.\n6.\n7.\n8.\n9.\n10.\n\nScore:'),
  ]),
  PlotTemplate('Multiple choice answer sheet', 'School', [
    TBox(20, 15, 9, 'bold', 'Answers'),
    TBox(
      20,
      35,
      6,
      'neat',
      '1.  A  B  C  D\n2.  A  B  C  D\n3.  A  B  C  D\n4.  A  B  C  D\n5.  A  B  C  D\n6.  A  B  C  D\n7.  A  B  C  D\n8.  A  B  C  D\n9.  A  B  C  D\n10. A  B  C  D',
    ),
  ]),
  PlotTemplate('Mind map centre', 'School', [TBox(80, 140, 9, 'bold', 'Topic')]),
  // Games and scores
  PlotTemplate('Card game score sheet', 'Games', [
    TBox(20, 15, 9, 'bold', 'Scores'),
    TBox(20, 35, 6, 'neat', 'Round    Player 1    Player 2    Player 3    Player 4\n1\n2\n3\n4\n5\n6\n7\n8\n\nTotal'),
  ]),
  PlotTemplate('Dice game score sheet', 'Games', [
    TBox(20, 15, 9, 'bold', 'Dice game'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Ones\nTwos\nThrees\nFours\nFives\nSixes\nBonus\n\nThree of a kind\nFour of a kind\nFull house\nSmall run\nLong run\nFive of a kind\nChance\n\nTotal',
    ),
  ]),
  PlotTemplate('Darts scoreboard', 'Games', [
    TBox(20, 15, 9, 'bold', 'Darts 501'),
    TBox(20, 35, 7, 'neat', 'Player 1          Player 2\n501                   501'),
  ]),
  PlotTemplate('Tournament bracket (8)', 'Games', [
    TBox(20, 15, 9, 'bold', 'Tournament'),
    TBox(
      20,
      35,
      6,
      'neat',
      '1. ________\n2. ________\n\n3. ________\n4. ________\n\n5. ________\n6. ________\n\n7. ________\n8. ________',
    ),
  ]),
  PlotTemplate('Treasure hunt clues', 'Games', [
    TBox(20, 15, 9, 'bold', 'Treasure hunt'),
    TBox(20, 35, 7, 'hand', 'Clue 1:\n\n\nClue 2:\n\n\nClue 3:\n\n\nClue 4:'),
  ]),
  PlotTemplate('Charades cards', 'Games', [
    TBox(20, 20, 9, 'bold', 'Act it out!'),
    TBox(20, 45, 8, 'neat', 'Brushing teeth\nRiding a bike\nCooking\nSwimming\nReading a book\nPlaying football'),
  ]),
  PlotTemplate('Would you rather', 'Games', [
    TBox(20, 15, 9, 'bold', 'Would you rather...'),
    TBox(
      20,
      35,
      7,
      'hand',
      'fly or be invisible?\n\nlive by the sea or the mountains?\n\nhave a cat or a dog?\n\nbe always early or always late?',
    ),
  ]),
  PlotTemplate('Hangman sheet', 'Games', [
    TBox(20, 15, 9, 'bold', 'Hangman'),
    TBox(20, 200, 8, 'neat', '_ _ _ _ _ _ _\n\nWrong letters:'),
  ]),
  PlotTemplate('Bingo caller sheet', 'Games', [
    TBox(20, 15, 9, 'bold', 'Bingo calls'),
    TBox(20, 35, 6, 'neat', '1-15     16-30     31-45     46-60     61-75'),
  ]),
  PlotTemplate('Football team sheet', 'Games', [
    TBox(20, 15, 9, 'bold', 'Team sheet'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Team:          Date:\nVersus:\n\n1.\n2.\n3.\n4.\n5.\n6.\n7.\n8.\n9.\n10.\n11.\n\nSubs:\n\nScore:',
    ),
  ]),
  // Travel
  PlotTemplate('Itinerary', 'Travel', [
    TBox(20, 15, 9, 'bold', 'Itinerary'),
    TBox(20, 35, 6, 'neat', 'Day 1:\n\n\nDay 2:\n\n\nDay 3:\n\n\nDay 4:\n\n\nDay 5:'),
  ]),
  PlotTemplate('Travel journal page', 'Travel', [
    TBox(20, 15, 10, 'script', 'Today in ...'),
    TBox(20, 40, 6, 'hand', 'Weather:\nWe saw:\n\nWe ate:\n\nBest moment:\n\nI want to remember:'),
  ]),
  PlotTemplate('Holiday countdown', 'Travel', [
    TBox(30, 30, 12, 'script', 'Days to go!'),
    TBox(30, 70, 9, 'neat', '10  9  8  7  6\n5  4  3  2  1'),
  ]),
  PlotTemplate('Luggage tag', 'Travel', [
    TBox(15, 15, 7, 'bold', 'If found, please return to'),
    TBox(15, 30, 6, 'neat', 'Name:\nPhone:\nEmail:'),
  ]),
  PlotTemplate('Road trip games', 'Travel', [
    TBox(20, 15, 9, 'bold', 'Spot it!'),
    TBox(
      20,
      35,
      7,
      'neat',
      '[ ] A red car\n[ ] A bridge\n[ ] A camel\n[ ] A truck\n[ ] A plane\n[ ] A mosque\n[ ] A petrol station\n[ ] A horse',
    ),
  ]),
  PlotTemplate('Address book page', 'Travel', [
    TBox(20, 15, 9, 'bold', 'Addresses'),
    TBox(20, 35, 6, 'neat', 'Name:\nAddress:\n\nPhone:\n\nName:\nAddress:\n\nPhone:\n\nName:\nAddress:\n\nPhone:'),
  ]),
  // Health
  PlotTemplate('Water tracker', 'Health', [
    TBox(20, 15, 9, 'bold', 'Water'),
    TBox(
      20,
      35,
      7,
      'neat',
      'Mon  O O O O O O O O\nTue  O O O O O O O O\nWed  O O O O O O O O\nThu  O O O O O O O O\nFri  O O O O O O O O\nSat  O O O O O O O O\nSun  O O O O O O O O',
    ),
  ]),
  PlotTemplate('Sleep log', 'Health', [
    TBox(20, 15, 9, 'bold', 'Sleep'),
    TBox(20, 35, 6, 'neat', 'Day       Bed       Up       Hours      How I feel\nMon\nTue\nWed\nThu\nFri\nSat\nSun'),
  ]),
  PlotTemplate('Workout log', 'Health', [
    TBox(20, 15, 9, 'bold', 'Workout'),
    TBox(20, 35, 6, 'neat', 'Date:\n\nExercise          Sets      Reps      Weight\n\n\n\n\n\nNotes:'),
  ]),
  PlotTemplate('Medicine schedule', 'Health', [
    TBox(20, 15, 9, 'bold', 'Medicines'),
    TBox(20, 35, 6, 'neat', 'Medicine         Dose        Morning   Noon   Evening   Night'),
  ]),
  PlotTemplate('Mood tracker', 'Health', [
    TBox(20, 15, 9, 'bold', 'Mood'),
    TBox(20, 35, 6, 'neat', 'Day   Great   Good   OK   Low\nMon\nTue\nWed\nThu\nFri\nSat\nSun'),
  ]),
  PlotTemplate('Steps tracker', 'Health', [
    TBox(20, 15, 9, 'bold', 'Steps'),
    TBox(20, 35, 6, 'neat', 'Goal:\n\nMon:\nTue:\nWed:\nThu:\nFri:\nSat:\nSun:\n\nTotal:'),
  ]),
  PlotTemplate('Doctor visit notes', 'Health', [
    TBox(20, 15, 9, 'bold', 'Doctor visit'),
    TBox(20, 35, 6, 'neat', 'Date:\nDoctor:\nWhy I went:\n\nWhat they said:\n\n\nMedicine:\nNext visit:'),
  ]),
  // Money
  PlotTemplate('Monthly budget', 'Money', [
    TBox(20, 15, 9, 'bold', 'Budget'),
    TBox(20, 35, 6, 'neat', 'Income:\n\nRent:\nBills:\nFood:\nTransport:\nSavings:\nFun:\nOther:\n\nLeft over:'),
  ]),
  PlotTemplate('Savings goal', 'Money', [
    TBox(20, 15, 9, 'bold', 'Saving for:'),
    TBox(
      20,
      35,
      7,
      'neat',
      'Goal:\n\n[ ] 10%\n[ ] 20%\n[ ] 30%\n[ ] 40%\n[ ] 50%\n[ ] 60%\n[ ] 70%\n[ ] 80%\n[ ] 90%\n[ ] Done!',
    ),
  ]),
  PlotTemplate('Bill tracker', 'Money', [
    TBox(20, 15, 9, 'bold', 'Bills'),
    TBox(20, 35, 6, 'neat', 'Bill               Due         Amount       Paid'),
  ]),
  PlotTemplate('Pocket money log', 'Money', [
    TBox(20, 15, 9, 'bold', 'My money'),
    TBox(20, 35, 6, 'neat', 'Date        In        Out        Left        What for'),
  ]),
  PlotTemplate('Expense log', 'Money', [
    TBox(20, 15, 9, 'bold', 'Expenses'),
    TBox(20, 35, 6, 'neat', 'Date        Item                    Category        Amount'),
  ]),
  // Party
  PlotTemplate('Party checklist', 'Party', [
    TBox(20, 15, 9, 'bold', 'Party plan'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Date:\nPlace:\nGuests:\n\n[ ] Invitations\n[ ] Food\n[ ] Cake\n[ ] Drinks\n[ ] Decorations\n[ ] Music\n[ ] Games\n[ ] Party bags',
    ),
  ]),
  PlotTemplate('Guest list', 'Party', [
    TBox(20, 15, 9, 'bold', 'Guest list'),
    TBox(20, 35, 6, 'neat', 'Name                         Invited    Coming    Gift'),
  ]),
  PlotTemplate('Party bag tag', 'Party', [
    TBox(20, 20, 9, 'script', 'Thanks for coming!'),
    TBox(20, 40, 7, 'hand', 'Love, {name}'),
  ]),
  PlotTemplate('Food labels for a buffet', 'Party', [
    TBox(20, 20, 8, 'serif', 'Vegetarian'),
    TBox(20, 50, 8, 'serif', 'Contains nuts'),
    TBox(20, 80, 8, 'serif', 'Gluten free'),
    TBox(20, 110, 8, 'serif', 'Spicy!'),
  ]),
  PlotTemplate('Baby shower game', 'Party', [
    TBox(20, 15, 9, 'bold', 'Guess the baby!'),
    TBox(20, 35, 6, 'neat', 'Your name:\n\nBirth date:\nTime:\nWeight:\nLength:\nHair colour:\nName ideas:'),
  ]),
  PlotTemplate('Eid gift card', 'Party', [
    TBox(30, 40, 12, 'script', 'Eid Mubarak'),
    TBox(30, 75, 7, 'hand', 'To {name},\nwith love and Eidiya!'),
  ]),
  PlotTemplate('Iftar invitation', 'Party', [
    TBox(30, 40, 12, 'script', 'Join us for Iftar'),
    TBox(30, 75, 7, 'neat', 'Date:\nTime: at Maghrib\nPlace:\nRSVP:'),
  ]),
  PlotTemplate('National Day card', 'Party', [
    TBox(30, 40, 11, 'bold', 'Happy National Day'),
    TBox(30, 75, 7, 'hand', 'Proud of our home.'),
  ]),
  // Garden
  PlotTemplate('Seed packet', 'Garden', [
    TBox(15, 15, 8, 'bold', 'Seeds'),
    TBox(15, 30, 6, 'neat', 'Plant:\nSaved on:\nSow:\nSpacing:\nHarvest:'),
  ]),
  PlotTemplate('Garden planner', 'Garden', [
    TBox(20, 15, 9, 'bold', 'Garden'),
    TBox(20, 35, 6, 'neat', 'Plant           Sown        Sprouted        Harvest'),
  ]),
  PlotTemplate('Watering rota', 'Garden', [
    TBox(20, 15, 9, 'bold', 'Watering'),
    TBox(20, 35, 6, 'neat', 'Mon:\nTue:\nWed:\nThu:\nFri:\nSat:\nSun:'),
  ]),
  // Labels
  PlotTemplate('Jar label with date', 'Labels', [
    TBox(15, 15, 9, 'script', 'Jam'),
    TBox(15, 32, 5, 'neat', 'Made: {date}'),
  ]),
  PlotTemplate('Shelf labels', 'Labels', [
    TBox(20, 20, 8, 'bold', 'Books'),
    TBox(20, 50, 8, 'bold', 'Toys'),
    TBox(20, 80, 8, 'bold', 'Games'),
    TBox(20, 110, 8, 'bold', 'Art'),
  ]),
  PlotTemplate('Drawer labels', 'Labels', [
    TBox(20, 20, 8, 'neat', 'Socks'),
    TBox(20, 45, 8, 'neat', 'T-shirts'),
    TBox(20, 70, 8, 'neat', 'Pyjamas'),
    TBox(20, 95, 8, 'neat', 'Jumpers'),
  ]),
  PlotTemplate('School book labels', 'Labels', [
    TBox(20, 20, 7, 'neat', 'Name: {name}\nSubject:\nClass:'),
    TBox(110, 20, 7, 'neat', 'Name: {name}\nSubject:\nClass:'),
    TBox(20, 60, 7, 'neat', 'Name: {name}\nSubject:\nClass:'),
    TBox(110, 60, 7, 'neat', 'Name: {name}\nSubject:\nClass:'),
  ]),
  PlotTemplate('Storage box label', 'Labels', [
    TBox(20, 20, 12, 'bold', 'BOX'),
    TBox(20, 45, 7, 'neat', 'Contents:\n\nRoom:'),
  ]),
  PlotTemplate('Lunch box label', 'Labels', [TBox(15, 15, 9, 'bold', '{name}'), TBox(15, 32, 6, 'neat', 'Class:')]),
  PlotTemplate('Medicine box label', 'Labels', [
    TBox(15, 15, 8, 'bold', 'Medicines'),
    TBox(15, 32, 5, 'neat', 'Check dates every 6 months.\nKeep out of reach of children.'),
  ]),
  PlotTemplate('Key tags', 'Labels', [
    TBox(20, 20, 7, 'bold', 'Front door'),
    TBox(20, 40, 7, 'bold', 'Back door'),
    TBox(20, 60, 7, 'bold', 'Garage'),
    TBox(20, 80, 7, 'bold', 'Car'),
  ]),
  // Letters
  PlotTemplate('Complaint letter', 'Letters', [
    TBox(130, 20, 5, 'neat', 'Your address\n\n{date}'),
    TBox(20, 60, 6, 'neat', 'Dear Sir or Madam,\n\nI am writing about\n\n\nI would like you to\n\n\nYours faithfully,'),
  ]),
  PlotTemplate('Reference letter outline', 'Letters', [
    TBox(
      20,
      20,
      6,
      'neat',
      'To whom it may concern,\n\nI have known {name} for\n\n\nThey are\n\n\nI recommend them for\n\n\nYours sincerely,',
    ),
  ]),
  PlotTemplate('Letter to a grandparent', 'Letters', [
    TBox(
      20,
      20,
      7,
      'hand',
      'Dear Grandma and Grandpa,\n\nThis week I\n\n\nMy favourite thing was\n\n\nI miss you!\nLove,',
    ),
  ]),
  PlotTemplate('Letter to a teacher', 'Letters', [
    TBox(20, 20, 7, 'hand', 'Dear Teacher,\n\nThank you for\n\n\nI learned\n\n\nFrom,'),
  ]),
  PlotTemplate('Apology letter', 'Letters', [
    TBox(
      20,
      20,
      7,
      'hand',
      'Dear {name},\n\nI am sorry that I\n\n\nNext time I will\n\n\nI hope you can forgive me.\n',
    ),
  ]),
  PlotTemplate('Welcome to the neighbourhood', 'Letters', [
    TBox(20, 20, 9, 'script', 'Welcome, neighbours!'),
    TBox(20, 45, 6, 'hand', 'We live at number\nIf you need anything, just knock.\nPhone:'),
  ]),
  // Certificates
  PlotTemplate('Certificate of achievement', 'Certificates', [
    TBox(30, 40, 12, 'serif', 'Certificate of Achievement'),
    TBox(30, 80, 7, 'neat', 'This is awarded to'),
    TBox(30, 100, 12, 'script', '{name}'),
    TBox(30, 140, 6, 'neat', 'for\n\nDate: {date}        Signed:'),
  ]),
  PlotTemplate('Certificate of attendance', 'Certificates', [
    TBox(30, 40, 12, 'serif', 'Certificate of Attendance'),
    TBox(30, 80, 7, 'neat', 'This certifies that'),
    TBox(30, 100, 12, 'script', '{name}'),
    TBox(30, 140, 6, 'neat', 'attended\n\nDate: {date}'),
  ]),
  PlotTemplate('Reading champion certificate', 'Certificates', [
    TBox(30, 40, 12, 'bold', 'Reading Champion!'),
    TBox(30, 80, 12, 'script', '{name}'),
    TBox(30, 110, 7, 'neat', 'has read ___ books this term.'),
  ]),
  PlotTemplate('Kindness award', 'Certificates', [
    TBox(30, 40, 12, 'script', 'Kindness Award'),
    TBox(30, 80, 12, 'neat', '{name}'),
    TBox(30, 110, 7, 'hand', 'for always helping others.'),
  ]),
  PlotTemplate('Sports day certificate', 'Certificates', [
    TBox(30, 40, 12, 'bold', 'Sports Day'),
    TBox(30, 70, 7, 'neat', 'Well done'),
    TBox(30, 90, 12, 'script', '{name}'),
    TBox(30, 125, 7, 'neat', 'Event:\nPlace:'),
  ]),
  PlotTemplate('Quran memorisation certificate', 'Certificates', [
    TBox(30, 40, 11, 'serif', 'Certificate of Memorisation'),
    TBox(30, 80, 12, 'script', '{name}'),
    TBox(30, 115, 7, 'neat', 'has memorised Surah\n\nDate: {date}'),
  ]),
  PlotTemplate('Gift voucher', 'Certificates', [
    TBox(20, 25, 12, 'script', 'Gift Voucher'),
    TBox(20, 55, 7, 'neat', 'For:\nFrom:\nWorth:\nValid until:'),
  ]),
  // Kids
  PlotTemplate('Reward chart', 'Kids', [
    TBox(20, 15, 10, 'bold', 'My stars'),
    TBox(20, 40, 7, 'neat', 'Mon  *\nTue  *\nWed  *\nThu  *\nFri  *\nSat  *\nSun  *\n\n7 stars =  '),
  ]),
  PlotTemplate('Morning routine', 'Kids', [
    TBox(20, 15, 10, 'bold', 'Morning'),
    TBox(
      20,
      40,
      8,
      'neat',
      '[ ] Wake up\n[ ] Wash face\n[ ] Brush teeth\n[ ] Get dressed\n[ ] Breakfast\n[ ] Pack bag\n[ ] Shoes on',
    ),
  ]),
  PlotTemplate('Bedtime routine', 'Kids', [
    TBox(20, 15, 10, 'bold', 'Bedtime'),
    TBox(20, 40, 8, 'neat', '[ ] Bath\n[ ] Pyjamas\n[ ] Brush teeth\n[ ] Tidy toys\n[ ] Story\n[ ] Lights out'),
  ]),
  PlotTemplate('All about me', 'Kids', [
    TBox(20, 15, 10, 'script', 'All about me'),
    TBox(
      20,
      40,
      7,
      'hand',
      'My name is\nI am ___ years old.\nMy favourite colour is\nMy favourite food is\nWhen I grow up I want to be\n\nThis is me:',
    ),
  ]),
  PlotTemplate('My family', 'Kids', [
    TBox(20, 15, 10, 'script', 'My family'),
    TBox(20, 200, 7, 'hand', 'There are ___ people in my family.'),
  ]),
  PlotTemplate('Colouring page title', 'Kids', [
    TBox(40, 20, 12, 'bold', 'Colour me in!'),
    TBox(40, 270, 5, 'neat', 'Name:'),
  ]),
  PlotTemplate('Tooth fairy letter', 'Kids', [
    TBox(20, 20, 9, 'script', 'Dear {name},'),
    TBox(20, 40, 7, 'hand', 'Thank you for your tooth!\nIt was very shiny.\nKeep brushing!\n\nLove,\nThe Tooth Fairy'),
  ]),
  PlotTemplate('Screen time tickets', 'Kids', [
    TBox(20, 20, 8, 'bold', '15 minutes screen time'),
    TBox(20, 50, 8, 'bold', '15 minutes screen time'),
    TBox(20, 80, 8, 'bold', '15 minutes screen time'),
    TBox(20, 110, 8, 'bold', '15 minutes screen time'),
  ]),
  // Notes
  PlotTemplate('Sticky-note reminder', 'Notes', [
    TBox(10, 10, 7, 'hand', "Don't forget:"),
    TBox(10, 25, 6, 'hand', ''),
  ]),
  PlotTemplate('Brain dump', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Brain dump'),
    TBox(20, 35, 6, 'neat', 'Everything on my mind:\n\n\n\n\n\n\nThe one thing to do first:'),
  ]),
  PlotTemplate('Pros and cons', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Decision:'),
    TBox(20, 35, 7, 'neat', 'Pros\n\n\n\n\n\nCons'),
  ]),
  PlotTemplate('Weekly review', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Week in review'),
    TBox(20, 35, 6, 'neat', 'Wins:\n\n\nLessons:\n\n\nNext week I will:\n\n\nGrateful for:'),
  ]),
  PlotTemplate('Book wish list', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Books to read'),
    TBox(20, 35, 6, 'neat', '[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]'),
  ]),
  PlotTemplate('Films to watch', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Films to watch'),
    TBox(20, 35, 6, 'neat', '[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]'),
  ]),
  PlotTemplate('Password hint sheet', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Hints (never the passwords)'),
    TBox(20, 35, 6, 'neat', 'Site:\nUser name:\nHint:\n\nSite:\nUser name:\nHint:'),
  ]),
  PlotTemplate('Daily gratitude', 'Notes', [
    TBox(20, 15, 10, 'script', 'Today I am grateful for'),
    TBox(20, 40, 7, 'hand', '1.\n\n2.\n\n3.'),
  ]),
  PlotTemplate('Prayer times card', 'Notes', [
    TBox(20, 20, 9, 'bold', 'Prayer times'),
    TBox(20, 40, 7, 'neat', 'Fajr:\nSunrise:\nDhuhr:\nAsr:\nMaghrib:\nIsha:'),
  ]),
  PlotTemplate('Quran reading tracker', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Quran reading'),
    TBox(
      20,
      35,
      6,
      'neat',
      'Juz  1  2  3  4  5  6  7  8  9 10\nJuz 11 12 13 14 15 16 17 18 19 20\nJuz 21 22 23 24 25 26 27 28 29 30',
    ),
  ]),
];

// --- Templates, generated by rule ---------------------------------------------------

List<PlotTemplate> _generated2() {
  final out = <PlotTemplate>[];
  // Bigger times tables (13 to 20), with and without answers.
  for (var n = 13; n <= 20; n++) {
    out.add(
      PlotTemplate('$n times table', 'Maths', [
        TBox(20, 15, 9, 'bold', '$n Times Table'),
        TBox(20, 35, 7, 'neat', [for (var i = 1; i <= 12; i++) '$i x $n = ${i * n}'].join('\n')),
      ]),
    );
    out.add(
      PlotTemplate('$n times table (fill in)', 'Maths', [
        TBox(20, 15, 9, 'bold', '$n Times Table'),
        TBox(20, 35, 7, 'neat', [for (var i = 1; i <= 12; i++) '$i x $n ='].join('\n')),
      ]),
    );
  }
  // Number bonds to 5 ... 20.
  for (var n = 5; n <= 20; n++) {
    out.add(
      PlotTemplate('Number bonds to $n', 'Maths', [
        TBox(20, 15, 9, 'bold', 'Number bonds to $n'),
        TBox(20, 35, n > 12 ? 5 : 7, 'neat', [for (var i = 0; i <= n; i++) '$i + ___ = $n'].join('\n')),
      ]),
    );
  }
  // Counting on and back in steps of 2 ... 12.
  for (var s = 2; s <= 12; s++) {
    out.add(
      PlotTemplate('Count in ${s}s', 'Maths', [
        TBox(20, 15, 9, 'bold', 'Count in ${s}s'),
        TBox(20, 35, 8, 'neat', [for (var i = 1; i <= 12; i++) i <= 3 ? '${i * s}' : '___'].join(', ')),
      ]),
    );
    out.add(
      PlotTemplate('Count back in ${s}s', 'Maths', [
        TBox(20, 15, 9, 'bold', 'Count back in ${s}s'),
        TBox(20, 35, 8, 'neat', [for (var i = 12; i >= 1; i--) i >= 10 ? '${i * s}' : '___'].join(', ')),
      ]),
    );
  }
  // Spelling tests and flash cards for every word list.
  for (final w in kWordLists.entries) {
    out.add(
      PlotTemplate('Spelling test: ${w.key}', 'Vocabulary', [
        TBox(20, 15, 9, 'bold', 'Spelling: ${w.key}'),
        TBox(
          20,
          35,
          7,
          'neat',
          'Name:\n\n${[for (var i = 1; i <= w.value.length; i++) '$i. ____________'].join('\n')}',
        ),
      ]),
    );
    out.add(
      PlotTemplate('Flash cards: ${w.key}', 'Vocabulary', [
        for (final (i, word) in w.value.take(12).indexed)
          TBox(i.isEven ? 20 : 115, 20.0 + (i ~/ 2) * 45, 10, 'bold', word),
      ]),
    );
  }
  // A habit tracker, a budget and goals for each month.
  for (final m in kMonths) {
    out.add(
      PlotTemplate('$m habit tracker', 'Calendar', [
        TBox(20, 15, 10, 'script', '$m habits'),
        TBox(20, 40, 5, 'neat', 'Habit             1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 ... 31'),
      ]),
    );
    out.add(
      PlotTemplate('$m budget', 'Calendar', [
        TBox(20, 15, 10, 'script', '$m budget'),
        TBox(20, 40, 6, 'neat', 'Income:\n\nBills:\nFood:\nTransport:\nSavings:\nOther:\n\nLeft:'),
      ]),
    );
    out.add(
      PlotTemplate('$m goals', 'Calendar', [
        TBox(20, 15, 10, 'script', '$m goals'),
        TBox(20, 40, 7, 'hand', '1.\n\n2.\n\n3.\n\nHow I did:'),
      ]),
    );
  }
  // Two-digit number practice 10 ... 20.
  for (var d = 10; d <= 20; d++) {
    out.add(
      PlotTemplate('Number practice: $d', 'Handwriting', [
        TBox(20, 15, 9, 'bold', 'Practise $d'),
        for (var r = 0; r < 6; r++) TBox(20, 40.0 + r * 30, 12, 'neat', List.filled(7, '$d').join('  ')),
      ]),
    );
  }
  // Joining practice from each lower-case letter.
  for (var c = 97; c <= 122; c++) {
    final l = String.fromCharCode(c);
    final pairs = [for (final v in 'aeiou'.split('')) '$l$v'].join(' ');
    out.add(
      PlotTemplate('Joining practice: $l', 'Handwriting', [
        TBox(20, 15, 9, 'bold', 'Join from $l'),
        for (var r = 0; r < 6; r++) TBox(20, 40.0 + r * 30, 12, 'cursive', pairs),
      ]),
    );
  }
  // A journal page for each day of the week.
  for (final d in kWeekdays) {
    out.add(
      PlotTemplate('$d journal', 'Calendar', [
        TBox(20, 15, 10, 'script', d),
        TBox(20, 40, 6, 'hand', 'Today I:\n\n\nI felt:\n\nI am proud that:\n\nTomorrow I will:'),
      ]),
    );
  }
  return out;
}

// --- Phrases ---------------------------------------------------------------------------

const _phrases2 = <String, List<String>>{
  'Dividers': [
    '* * * * *',
    '~ ~ ~ ~ ~ ~ ~',
    '- - - - - - - - - -',
    '=========================',
    '-------------------------',
    '_________________________',
    '+ + + + + + +',
    'o o o o o o o',
    '<> <> <> <> <>',
    '-=-=-=-=-=-=-=-=-',
    '~*~*~*~*~*~',
    '.:.:.:.:.:.:.:.',
    '/\\/\\/\\/\\/\\/\\/\\',
    '--- o ---',
    '*** ~ ***',
    '# # # # # #',
    '>> >> >> >>',
    '. . . . . . . . . .',
    '| | | | | | | | |',
    '(  )  (  )  (  )',
    '[ ] [ ] [ ] [ ] [ ]',
    '<3 <3 <3',
    ':) :) :)',
    '+-----------------------+',
    '|                       |',
    '~~~ The End ~~~',
    '- page break -',
    '* * * the end * * *',
    '... to be continued ...',
    'xoxo',
  ],
  'Fill-in lines': [
    'Name: ______________________',
    'Date: ____ / ____ / ________',
    'Signed: ____________________',
    'Class: ________  Number: ____',
    'Score: ______ / ______',
    'Time: ____ : ____',
    'Phone: _____________________',
    'Email: _____________________',
    'Address: ___________________',
    'Total: _______',
    'Mark: ____ out of ____',
    'Parent signature: ______________',
    'Teacher signature: _____________',
    'Start: ______  Finish: ______',
    'Amount: ___________',
    '[ ] Yes   [ ] No',
    '[ ] Agree   [ ] Disagree',
    'Rating:  1  2  3  4  5',
    'Circle one:  A   B   C   D',
    'Answer: _____________________',
  ],
  'Signs': [
    'Please knock',
    'Please wait here',
    'Ring the bell',
    'Deliveries at the back',
    'No entry',
    'Staff only',
    'Mind the step',
    'Caution: hot',
    'Please wipe your feet',
    'Please queue here',
    'Toilets',
    'Prayer room',
    'Ladies',
    'Gents',
    'Lift out of order',
    'Fire exit',
    'Keep clear',
    'Be right back',
    'Closed for lunch',
    'Opening soon',
    'Sold out',
    'Reserved',
    'Free - please take one',
    'Please switch off the lights',
    'Turn off the tap',
    'Recycling',
    'General waste',
    'Lost and found',
    'Library - quiet zone',
    'Photography not allowed',
    'Masks welcome',
    'Wash your hands',
    'Mind your head',
    'Slippery floor',
    'Baby sleeping - please knock gently',
    'Do not feed the cat',
    'Pull',
    'Push',
    'In',
    'Out',
  ],
  'Encouragement': [
    'You can do hard things.',
    'Believe in yourself.',
    'Keep going!',
    'Mistakes help us learn.',
    'Every day is a fresh start.',
    'Be proud of how far you have come.',
    'You are stronger than you think.',
    'Progress, not perfection.',
    'Your best is enough.',
    'One page at a time.',
    'Take a deep breath.',
    'You make a difference.',
    'Kindness is a superpower.',
    'Try something new today.',
    'Be the reason someone smiles.',
    'Small wins count.',
    'Stay curious.',
    'Rest is part of the work.',
    'Do it with heart.',
    'You belong here.',
    'Today is a good day to learn.',
    'Be brave.',
    'Shine bright!',
    'Dream, plan, do.',
    'Good things take time.',
  ],
  'Teacher comments': [
    'A super piece of work!',
    'Lovely presentation.',
    'Great use of vocabulary.',
    'Good effort - check your spelling.',
    'Please finish this at home.',
    'Show me how you got this answer.',
    'Excellent reasoning.',
    'Remember to underline the date and title.',
    'Super sentences!',
    'Great improvement!',
    'Watch your letter sizes.',
    'Please read the instructions again.',
    'Well organised.',
    'Fantastic detail.',
    'Lovely joined handwriting.',
    'Good start - add more detail.',
    'Check your units.',
    'Clear and accurate.',
    'Brilliant teamwork.',
    'Correct method, check the last step.',
    'Use paragraphs.',
    'Great question!',
    'You followed the success criteria.',
    'Next step:',
    'Two stars and a wish:',
  ],
  'Love notes': [
    'I love you.',
    'You make me smile.',
    'Thinking of you today.',
    'You are my favourite person.',
    'Have a lovely day, I love you!',
    'You are amazing.',
    'So lucky to have you.',
    'You light up my day.',
    'Forever yours,',
    'Missing you already.',
    'Love you to the moon and back.',
    'You are my sunshine.',
    'Happy to be yours.',
    'Just because.',
    'Can\'t wait to see you tonight.',
    'Thank you for being you.',
    'With all my heart,',
    'You and me.',
    'Always,',
    'Here\'s a hug for you.',
  ],
  'Seasonal greetings': [
    'Happy Eid al-Fitr!',
    'Happy Eid al-Adha!',
    'Eid Saeed!',
    'Kul am wa antum bikhair.',
    'Happy Hijri New Year!',
    'Blessed Ramadan.',
    'Mubarak alaikum al-shahr.',
    'Happy National Day!',
    'Happy Flag Day!',
    'Happy Diwali!',
    'Happy Hanukkah!',
    'Happy Lunar New Year!',
    'Happy Nowruz!',
    'Happy Easter!',
    'Happy Thanksgiving!',
    'Happy Teachers\' Day!',
    'Happy Children\'s Day!',
    'Happy Women\'s Day!',
    'Happy Earth Day!',
    'Happy first day of school!',
    'Happy summer holidays!',
    'Welcome back to school!',
    'Happy weekend!',
    'Happy Friday!',
    'Jumuah Mubarak.',
  ],
  'Party': [
    'You\'re invited!',
    'Join us to celebrate',
    'Let\'s party!',
    'Please RSVP by',
    'Dress code:',
    'Bring your swimsuit!',
    'Surprise party - shhh!',
    'Cake time!',
    'Thanks for celebrating with us.',
    'Party starts at',
    'Gifts are optional.',
    'Games, food and fun!',
    'Hope you can make it!',
    'Save the date!',
    'Let them eat cake.',
  ],
  'Office': [
    'Please sign and return.',
    'For your information.',
    'Action needed by',
    'Please see attached.',
    'Following up on',
    'As discussed,',
    'Thank you for your patience.',
    'Looking forward to hearing from you.',
    'Please call me back.',
    'Out of office until',
    'In a meeting',
    'Back at',
    'Do not remove',
    'Please file',
    'Signed copy',
    'Original',
    'Second notice',
    'Payment due',
    'With compliments',
    'Thank you for your business.',
  ],
  'Spices': [
    'Cumin',
    'Coriander',
    'Turmeric',
    'Paprika',
    'Smoked paprika',
    'Chilli powder',
    'Chilli flakes',
    'Cinnamon',
    'Cardamom',
    'Cloves',
    'Nutmeg',
    'Ginger',
    'Black pepper',
    'White pepper',
    'Allspice',
    'Bay leaves',
    'Oregano',
    'Thyme',
    'Rosemary',
    'Basil',
    'Mint',
    'Parsley',
    'Dill',
    'Sumac',
    'Zaatar',
    'Saffron',
    'Fennel seeds',
    'Mustard seeds',
    'Curry powder',
    'Garam masala',
    'Baharat',
    'Mixed spice',
    'Star anise',
    'Fenugreek',
    'Garlic powder',
    'Onion powder',
    'Sesame seeds',
    'Nigella seeds',
    'Vanilla',
    'Loomi (dried lime)',
  ],
  'Storage labels': [
    'Batteries',
    'Chargers',
    'Cables',
    'Light bulbs',
    'Tools',
    'Screws',
    'Glue',
    'Tape',
    'Wrapping paper',
    'Ribbons',
    'Craft paper',
    'Paints',
    'Brushes',
    'Pens',
    'Pencils',
    'Markers',
    'Crayons',
    'Stickers',
    'Puzzles',
    'Board games',
    'Lego',
    'Dolls',
    'Cars',
    'Sports kit',
    'Winter clothes',
    'Summer clothes',
    'Baby clothes',
    'Towels',
    'Bed sheets',
    'First aid',
    'Cleaning',
    'Documents',
    'Photos',
    'Keepsakes',
    'Holiday decorations',
    'Eid decorations',
    'Spare parts',
    'Manuals',
    'Keys',
    'Donate',
  ],
  'Bathroom and laundry': [
    'Towels',
    'Hand towels',
    'Toilet rolls',
    'Soap',
    'Shampoo',
    'Toothpaste',
    'Cotton pads',
    'Hair things',
    'Washing powder',
    'Fabric softener',
    'Darks',
    'Lights',
    'Whites',
    'To iron',
    'Ironed',
    'Odd socks',
    'Hand wash only',
    'Dry cleaning',
  ],
  'Proverbs (more)': [
    'A stitch in time saves nine.',
    'All roads lead to Rome.',
    'An ounce of prevention is worth a pound of cure.',
    'Beggars cannot be choosers.',
    'Blood is thicker than water.',
    'Do not bite the hand that feeds you.',
    'Do not put all your eggs in one basket.',
    'Early to bed and early to rise.',
    'Familiarity breeds contempt.',
    'Good fences make good neighbours.',
    'He who laughs last laughs best.',
    'If it is not broken, do not fix it.',
    'It is no use crying over spilt milk.',
    'Let sleeping dogs lie.',
    'Money does not grow on trees.',
    'No news is good news.',
    'Nothing ventured, nothing gained.',
    'One good turn deserves another.',
    'Practice is better than theory.',
    'Promises are made to be kept.',
    'The apple does not fall far from the tree.',
    'The proof of the pudding is in the eating.',
    'There is no time like the present.',
    'Too many cooks spoil the broth.',
    'Trust, but check.',
    'Two wrongs do not make a right.',
    'What is done is done.',
    'Where there is light, there is hope.',
    'A good name is better than riches.',
    'He who plants a tree plants a hope.',
  ],
};
