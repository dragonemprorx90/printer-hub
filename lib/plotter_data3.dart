// Round-3 content for the plotter editor, spliced into the lists in
// plotter_data.dart. ASCII only; checked by test/plotter_tools_test.dart
// (unique, ASCII, inside the tray) and test/plotter_more3_test.dart.
part of 'plotter_data.dart';

const _papers3 = <PaperPreset>[
  PaperPreset('Square 70', 'Square', 70, 70),
  PaperPreset('Square 90', 'Square', 90, 90),
  PaperPreset('Square 110', 'Square', 110, 110),
  PaperPreset('Square 130', 'Square', 130, 130),
  PaperPreset('Square 160', 'Square', 160, 160),
  PaperPreset('Square 170', 'Square', 170, 170),
  PaperPreset('Square 190', 'Square', 190, 190),
  PaperPreset('Postcard 6x9 in', 'Cards', 152, 229),
  PaperPreset('Card 120 x 170', 'Cards', 120, 170),
  PaperPreset('Card 150 x 200', 'Cards', 150, 200),
  PaperPreset('Tent card face 100 x 210', 'Cards', 100, 210),
  PaperPreset('Menu card 100 x 280', 'Cards', 100, 280),
  PaperPreset('Half A4 long 105 x 297', 'ISO', 105, 297),
  PaperPreset('A4 strip 70 x 297', 'ISO', 70, 297),
  PaperPreset('Bookmark 60 x 200', 'Small', 60, 200),
  PaperPreset('Bookmark 45 x 160', 'Small', 45, 160),
  PaperPreset('Ticket 70 x 150', 'Small', 70, 150),
  PaperPreset('Ticket 55 x 140', 'Small', 55, 140),
  PaperPreset('Coupon 75 x 185', 'Small', 75, 185),
  PaperPreset('Wine label 90 x 120', 'Small', 90, 120),
  PaperPreset('Jar label 60 x 100', 'Small', 60, 100),
  PaperPreset('Hang tag 50 x 100', 'Small', 50, 100),
  PaperPreset('Seed envelope 70 x 95', 'Envelopes', 70, 95),
  PaperPreset('Coin envelope 57 x 89', 'Envelopes', 57, 89),
  PaperPreset('Square envelope 120', 'Envelopes', 120, 120),
  PaperPreset('Envelope 130 x 180', 'Envelopes', 130, 180),
  PaperPreset('Square envelope 160', 'Envelopes', 160, 160),
  PaperPreset('Square envelope 190', 'Envelopes', 190, 190),
  PaperPreset('Shipping label 100 x 150', 'Small', 100, 150),
  PaperPreset('Weekly planner page 95 x 188', 'Notebooks', 95, 188),
  PaperPreset('Field journal 120 x 180', 'Notebooks', 120, 180),
  PaperPreset('Stationery 140 x 200', 'Notebooks', 140, 200),
  PaperPreset('Stationery 160 x 230', 'Notebooks', 160, 230),
  PaperPreset('Letter paper 170 x 250', 'Notebooks', 170, 250),
  PaperPreset('Certificate 200 x 280', 'ISO', 200, 280),
  PaperPreset('Mini poster 180 x 250', 'ISO', 180, 250),
  PaperPreset('Recipe card 100 x 150', 'Cards', 100, 150),
];

const _pens3 = <PenSpec>[
  PenSpec('Pilot G2 0.38 Blue', 0xFF1E50D8, 0.38, 'Gel, extra fine'),
  PenSpec('Pilot G2 0.7 Purple', 0xFF6A1B9A, 0.7, 'Gel'),
  PenSpec('Pilot G2 0.7 Pink', 0xFFEC407A, 0.7, 'Gel'),
  PenSpec('Pilot G2 0.7 Orange', 0xFFEF6C00, 0.7, 'Gel'),
  PenSpec('Pilot Juice Up 0.4 Black', 0xFF151518, 0.4, 'Gel, fine'),
  PenSpec('Pilot FriXion 0.5 Green', 0xFF2E7D32, 0.5, 'Erasable with heat'),
  PenSpec('Pilot FriXion 0.7 Purple', 0xFF7B1FA2, 0.7, 'Erasable with heat'),
  PenSpec('Pilot Varsity fountain Black', 0xFF1B1B1F, 0.6, 'Disposable fountain pen; slow speed'),
  PenSpec('Pilot Parallel 3.8', 0xFF1B1B1F, 3.8, 'Calligraphy nib; line width depends on direction'),
  PenSpec('Uni-ball Signo 0.38 Blue', 0xFF1E3FB8, 0.38, 'Gel, fine'),
  PenSpec('Uni-ball Signo Broad White', 0xFFF5F5F5, 1.0, 'For dark card'),
  PenSpec('Uni-ball Vision Elite Black', 0xFF111111, 0.5, 'Liquid ink'),
  PenSpec('Uni Jetstream 0.5 Red', 0xFFD32F2F, 0.5, 'Hybrid ink'),
  PenSpec('Uni Pin 0.05 Black', 0xFF111111, 0.05, 'Hair line; slow down'),
  PenSpec('Uni Pin 0.8 Black', 0xFF111111, 0.8, 'Fineliner, bold'),
  PenSpec('Sakura Pigma Micron 02', 0xFF111111, 0.3, 'Archival fineliner'),
  PenSpec('Sakura Pigma Micron 03 Blue', 0xFF203A9A, 0.35, 'Archival fineliner'),
  PenSpec('Sakura Pigma Micron 05 Green', 0xFF2E7D32, 0.45, 'Archival fineliner'),
  PenSpec('Sakura Pigma Micron 05 Purple', 0xFF6A1B9A, 0.45, 'Archival fineliner'),
  PenSpec('Sakura Pigma Micron 05 Orange', 0xFFEF6C00, 0.45, 'Archival fineliner'),
  PenSpec('Sakura Gelly Roll 08 Black', 0xFF111111, 0.4, 'Gel'),
  PenSpec('Sakura Gelly Roll Stardust Gold', 0xFFD4AF37, 0.5, 'Glitter gel, for dark card'),
  PenSpec('Sakura Gelly Roll Souffle Pink', 0xFFF8BBD0, 0.6, 'Opaque, raised line'),
  PenSpec('Staedtler triplus 0.3 Dark green', 0xFF1B5E20, 0.3, 'Fineliner'),
  PenSpec('Staedtler triplus 0.3 Grey', 0xFF757575, 0.3, 'Fineliner'),
  PenSpec('Stabilo point 88 Grey', 0xFF757575, 0.4, 'Fineliner'),
  PenSpec('Stabilo point 88 Dark blue', 0xFF1A237E, 0.4, 'Fineliner'),
  PenSpec('Faber-Castell Pitt XS Black', 0xFF111111, 0.1, 'India ink fineliner'),
  PenSpec('Faber-Castell Pitt S Sepia', 0xFF6D4C41, 0.3, 'India ink fineliner'),
  PenSpec('Copic Multiliner 0.05', 0xFF111111, 0.05, 'Fineliner'),
  PenSpec('Copic Multiliner 0.1', 0xFF111111, 0.1, 'Fineliner'),
  PenSpec('Copic Multiliner 0.5', 0xFF111111, 0.5, 'Fineliner'),
  PenSpec('Pentel EnerGel 0.5 Red', 0xFFD32F2F, 0.5, 'Gel, fast drying'),
  PenSpec('Pentel EnerGel 0.5 Blue', 0xFF1E4BD2, 0.5, 'Gel, fast drying'),
  PenSpec('Tombow Fudenosuke Soft Black', 0xFF111111, 1.0, 'Soft brush tip; keep the lift high'),
  PenSpec('Zebra Sarasa 0.5 Green', 0xFF2E7D32, 0.5, 'Gel'),
  PenSpec('Zebra Mildliner Pink', 0xFFF48FB1, 3.0, 'Soft highlighter; for fills'),
  PenSpec('Muji hexagonal 0.38 Red', 0xFFD32F2F, 0.38, 'Gel'),
  PenSpec('Fountain pen, medium nib, blue ink', 0xFF1A3A9A, 0.7, 'Slow speed; let it dry'),
  PenSpec('Molotow One4All 1 mm White', 0xFFF7F7F7, 1.0, 'Paint marker for dark card'),
  PenSpec('Artline 200 0.4 Black', 0xFF111111, 0.4, 'Fineliner'),
  PenSpec('Artline 200 0.4 Blue', 0xFF1E4FC4, 0.4, 'Fineliner'),
  PenSpec('Graphite pencil 2B', 0xFF424242, 0.6, 'Soft and dark; press harder'),
  PenSpec('Graphite pencil 4H', 0xFF9E9E9E, 0.4, 'Hard and light; for guide lines'),
  PenSpec('Silver gel pen 0.8', 0xFFC0C0C0, 0.8, 'For dark card'),
  PenSpec('Gold paint marker 0.7', 0xFFC9A227, 0.7, 'For dark card'),
];

const _dateFormats3 = <String>[
  'dd-MM-yyyy',
  'MM-dd-yyyy',
  'd/M',
  'M/d',
  'dd/MM',
  'MMM yy',
  'yy-MM-dd',
  'h a',
  'HH:mm EEEE',
  'd MMMM, EEEE',
  'Week w of yyyy',
  'EEEE d/M',
];

/// Guide kinds the page knows how to draw (the painter's switch). Checked by tests.
const kGuideKinds = {
  'ruled', 'grid', 'dots', 'iso', 'staff', 'calli', 'cols', 'cornell', 'thirds', 'cross', 'golden', //
  'fold', 'quarter', 'envelope', 'labels', 'hex', 'polar', 'margin', 'slant',
};

const _guides3 = <Guide>[
  Guide('Hex grid, 5 mm', 'hex', 5),
  Guide('Hex grid, 8 mm', 'hex', 8),
  Guide('Hex grid, 10 mm', 'hex', 10),
  Guide('Hex grid, 15 mm', 'hex', 15),
  Guide('Hex grid, 20 mm', 'hex', 20),
  Guide('Hex grid, 25 mm', 'hex', 25),
  Guide('Circles every 5 mm', 'polar', 5),
  Guide('Circles every 10 mm', 'polar', 10),
  Guide('Circles and spokes, 10 mm / 15 deg', 'polar', 10, 15),
  Guide('Circles and spokes, 10 mm / 30 deg', 'polar', 10, 30),
  Guide('Circles and spokes, 20 mm / 45 deg', 'polar', 20, 45),
  Guide('Circles and spokes, 5 mm / 10 deg', 'polar', 5, 10),
  Guide('Margin box, 5 mm', 'margin', 5),
  Guide('Margin box, 10 mm', 'margin', 10),
  Guide('Margin box, 15 mm', 'margin', 15),
  Guide('Margin box, 20 mm', 'margin', 20),
  Guide('Margin box, 25 mm', 'margin', 25),
  Guide('Slant lines 55 deg, 5 mm', 'slant', 5, 55),
  Guide('Slant lines 55 deg, 8 mm', 'slant', 8, 55),
  Guide('Slant lines 55 deg, 10 mm', 'slant', 10, 55),
  Guide('Slant lines 65 deg, 10 mm', 'slant', 10, 65),
  Guide('Slant lines 75 deg, 15 mm', 'slant', 15, 75),
  Guide('Slant lines 45 deg, 10 mm', 'slant', 10, 45),
  Guide('Ruled, 4.5 mm (tiny)', 'ruled', 4.5),
  Guide('Ruled, 13 mm', 'ruled', 13),
  Guide('Ruled, 20 mm (posters)', 'ruled', 20),
  Guide('Ruled, 25 mm (big letters)', 'ruled', 25),
  Guide('Ruled with 15 mm margin', 'ruled', 7, 15),
  Guide('Ruled with 50 mm margin', 'ruled', 10, 50),
  Guide('Graph, 2.5 mm', 'grid', 2.5),
  Guide('Graph, 6 mm', 'grid', 6),
  Guide('Graph, 7 mm', 'grid', 7),
  Guide('Dot grid, 6 mm', 'dots', 6),
  Guide('Dot grid, 12 mm', 'dots', 12),
  Guide('Dot grid, 15 mm', 'dots', 15),
  Guide('Isometric, 4 mm', 'iso', 4),
  Guide('Isometric, 6 mm', 'iso', 6),
  Guide('Isometric, 12 mm', 'iso', 12),
  Guide('Handwriting, 3.5 mm x-height', 'calli', 3.5),
  Guide('Handwriting, 4.5 mm x-height', 'calli', 4.5),
  Guide('Handwriting, 12 mm x-height', 'calli', 12),
  Guide('Music staves, wide gaps', 'staff', 2, 30),
  Guide('Seven columns', 'cols', 7),
  Guide('Eight columns', 'cols', 8),
  Guide('Label sheet 2 x 9', 'labels', 2, 9),
  Guide('Label sheet 3 x 5', 'labels', 3, 5),
  Guide('Label sheet 4 x 8', 'labels', 4, 8),
  Guide('Label sheet 5 x 10', 'labels', 5, 10),
  Guide('Strips 1 x 6', 'labels', 1, 6),
  Guide('Label sheet 6 x 10', 'labels', 6, 10),
  Guide('Fold at a quarter (74 mm)', 'fold', 74.25),
  Guide('Fold at three quarters (223 mm)', 'fold', 222.75),
];

/// Round-3 mail-merge sample lists (added to kMergeSamples).
final _mergeSamples3 = <String, List<String>>{
  'Hours 00 to 23': [for (var i = 0; i < 24; i++) '${i.toString().padLeft(2, '0')}:00'],
  'Minutes 00 to 55 by 5': [for (var i = 0; i < 60; i += 5) ':${i.toString().padLeft(2, '0')}'],
  'Even numbers 2 to 40': [for (var i = 2; i <= 40; i += 2) '$i'],
  'Odd numbers 1 to 39': [for (var i = 1; i < 40; i += 2) '$i'],
  'Multiples of 5 to 100': [for (var i = 5; i <= 100; i += 5) '$i'],
  'Multiples of 10 to 200': [for (var i = 10; i <= 200; i += 10) '$i'],
  'Roman numerals I to XII': ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI', 'XII'],
  'Ordinals 1st to 10th': ['1st', '2nd', '3rd', '4th', '5th', '6th', '7th', '8th', '9th', '10th'],
  'Greek letters': [
    'Alpha',
    'Beta',
    'Gamma',
    'Delta',
    'Epsilon',
    'Zeta',
    'Eta',
    'Theta',
    'Iota',
    'Kappa',
    'Lambda',
    'Mu',
  ],
  'NATO alphabet': ['Alfa', 'Bravo', 'Charlie', 'Delta', 'Echo', 'Foxtrot', 'Golf', 'Hotel', 'India', 'Juliett'],
  'Musical notes': ['Do', 'Re', 'Mi', 'Fa', 'Sol', 'La', 'Ti'],
  'Rainbow colours': ['Red', 'Orange', 'Yellow', 'Green', 'Blue', 'Indigo', 'Violet'],
  'Months short': ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
  'Weekdays short': ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
  'Fruit': ['Apple', 'Banana', 'Orange', 'Mango', 'Grapes', 'Pear', 'Peach', 'Watermelon', 'Pomegranate', 'Fig'],
  'Vegetables': ['Carrot', 'Potato', 'Tomato', 'Cucumber', 'Onion', 'Pepper', 'Spinach', 'Aubergine', 'Courgette'],
  'Animals': ['Cat', 'Dog', 'Camel', 'Horse', 'Falcon', 'Lion', 'Elephant', 'Giraffe', 'Dolphin', 'Turtle'],
  'Arab capitals': [
    'Abu Dhabi',
    'Riyadh',
    'Doha',
    'Kuwait City',
    'Manama',
    'Muscat',
    'Cairo',
    'Amman',
    'Beirut',
    'Rabat',
  ],
  'World capitals': ['London', 'Paris', 'Tokyo', 'Delhi', 'Beijing', 'Washington', 'Ottawa', 'Canberra', 'Nairobi'],
  'Elements 1 to 20': [
    'Hydrogen', 'Helium', 'Lithium', 'Beryllium', 'Boron', 'Carbon', 'Nitrogen', 'Oxygen', 'Fluorine', 'Neon', //
    'Sodium', 'Magnesium', 'Aluminium', 'Silicon', 'Phosphorus', 'Sulfur', 'Chlorine', 'Argon', 'Potassium', 'Calcium',
  ],
  'Herbs': ['Basil', 'Mint', 'Parsley', 'Coriander', 'Dill', 'Thyme', 'Rosemary', 'Sage', 'Oregano'],
  'Nuts and seeds': ['Almonds', 'Cashews', 'Pistachios', 'Walnuts', 'Hazelnuts', 'Peanuts', 'Sunflower seeds'],
  'Tea': ['Black tea', 'Green tea', 'Karak', 'Chamomile', 'Mint tea', 'Earl Grey', 'Hibiscus'],
  'Coffee drinks': ['Espresso', 'Americano', 'Latte', 'Cappuccino', 'Flat white', 'Arabic coffee', 'Mocha'],
  'Sports': ['Football', 'Basketball', 'Tennis', 'Swimming', 'Cricket', 'Padel', 'Running', 'Cycling'],
  'Instruments': ['Piano', 'Guitar', 'Violin', 'Oud', 'Drums', 'Flute', 'Trumpet', 'Qanun'],
  'Classroom jobs': ['Line leader', 'Door holder', 'Paper passer', 'Board cleaner', 'Plant waterer', 'Librarian'],
  'Party jobs': ['Balloons', 'Music', 'Games', 'Food', 'Drinks', 'Clean-up', 'Photos'],
  'Prayers': ['Fajr', 'Dhuhr', 'Asr', 'Maghrib', 'Isha'],
  'Short surahs': [
    'Al-Fatiha', 'An-Nas', 'Al-Falaq', 'Al-Ikhlas', 'Al-Masad', 'An-Nasr', //
    'Al-Kafirun', 'Al-Kawthar', 'Al-Maun', 'Quraysh', 'Al-Fil',
  ],
  'Shapes 3D': ['Cube', 'Cuboid', 'Sphere', 'Cylinder', 'Cone', 'Pyramid', 'Prism'],
  'Feelings': ['Happy', 'Calm', 'Excited', 'Proud', 'Tired', 'Worried', 'Sad', 'Angry'],
};

/// Word lists used by the round-3 generated templates.
const kWordLists3 = <String, List<String>>{
  'Clothes': ['shirt', 'trousers', 'dress', 'skirt', 'jacket', 'coat', 'socks', 'shoes', 'hat', 'scarf'],
  'Sports words': ['football', 'tennis', 'swimming', 'running', 'goal', 'team', 'match', 'score', 'race'],
  'Birds': ['falcon', 'eagle', 'owl', 'parrot', 'pigeon', 'sparrow', 'flamingo', 'penguin', 'ostrich'],
  'Insects': ['ant', 'bee', 'butterfly', 'beetle', 'ladybird', 'grasshopper', 'dragonfly', 'mosquito'],
  'Sea animals': ['fish', 'shark', 'whale', 'dolphin', 'octopus', 'crab', 'turtle', 'jellyfish', 'starfish'],
  'Countries': ['Egypt', 'France', 'India', 'Japan', 'Brazil', 'Canada', 'Kenya', 'Oman', 'Spain', 'China'],
  'Flowers': ['rose', 'tulip', 'daisy', 'lily', 'jasmine', 'sunflower', 'orchid', 'lotus'],
  'Trees': ['palm', 'oak', 'pine', 'olive', 'apple', 'cedar', 'willow', 'ghaf'],
  'Tools': ['hammer', 'saw', 'drill', 'spanner', 'screwdriver', 'pliers', 'tape measure', 'level'],
  'Furniture': ['table', 'chair', 'sofa', 'bed', 'desk', 'shelf', 'wardrobe', 'lamp', 'cupboard'],
  'Drinks': ['water', 'milk', 'juice', 'tea', 'coffee', 'laban', 'lemonade', 'smoothie'],
  'Breakfast': ['bread', 'eggs', 'cheese', 'olives', 'honey', 'yoghurt', 'cereal', 'toast', 'dates'],
  'Desserts': ['cake', 'ice cream', 'biscuit', 'pudding', 'kunafa', 'luqaimat', 'pie', 'jelly'],
  'Verbs': ['run', 'jump', 'swim', 'read', 'write', 'think', 'build', 'draw', 'sing', 'listen'],
  'Adjectives': ['big', 'small', 'bright', 'quiet', 'brave', 'gentle', 'fierce', 'shiny', 'tiny', 'huge'],
  'Adverbs': ['quickly', 'slowly', 'quietly', 'loudly', 'carefully', 'happily', 'bravely', 'gently'],
  'Prepositions': ['in', 'on', 'under', 'over', 'between', 'behind', 'beside', 'through', 'above'],
  'Conjunctions': ['and', 'but', 'or', 'so', 'because', 'although', 'when', 'while', 'if', 'unless'],
  'Homophones': ['there - their', 'to - too', 'see - sea', 'hear - here', 'night - knight', 'write - right'],
  'Compound words': ['sunflower', 'rainbow', 'football', 'toothbrush', 'notebook', 'butterfly', 'sandcastle'],
  'Silent letters': ['knee', 'write', 'lamb', 'island', 'castle', 'gnome', 'wrist', 'thumb', 'listen'],
  'Double letters': ['apple', 'rabbit', 'ladder', 'kitten', 'balloon', 'bubble', 'happy', 'summer'],
  'ing words': ['running', 'swimming', 'reading', 'writing', 'singing', 'playing', 'jumping', 'cooking'],
  'Plurals': ['boxes', 'babies', 'mice', 'children', 'leaves', 'teeth', 'feet', 'wolves', 'geese'],
  'Pets': ['cat', 'dog', 'rabbit', 'hamster', 'goldfish', 'parrot', 'tortoise', 'guinea pig'],
  'Dinosaurs': ['T-rex', 'triceratops', 'stegosaurus', 'diplodocus', 'velociraptor', 'pterodactyl'],
  'Space words': ['rocket', 'planet', 'star', 'moon', 'orbit', 'comet', 'galaxy', 'astronaut', 'telescope'],
  'Computer words': ['keyboard', 'mouse', 'screen', 'file', 'folder', 'internet', 'password', 'printer'],
  'Desert animals': ['camel', 'oryx', 'gazelle', 'fox', 'scorpion', 'lizard', 'falcon', 'hare'],
  'Weather words': ['thunder', 'lightning', 'drizzle', 'breeze', 'humid', 'sandstorm', 'frost', 'rainbow'],
};

// --- Templates, written by hand ------------------------------------------------------

const _handTemplates3 = <PlotTemplate>[
  // Business
  PlotTemplate('Price list', 'Business', [
    TBox(20, 15, 10, 'bold', 'Price list'),
    TBox(20, 40, 6, 'neat', 'Item                                  Price\n\n\n\n\n\n\n\n'),
  ]),
  PlotTemplate('Order form', 'Business', [
    TBox(20, 15, 10, 'bold', 'Order form'),
    TBox(20, 40, 6, 'neat', 'Name:\nPhone:\nDate:\n\nItem             Qty      Price      Total\n\n\n\n\nGrand total:'),
  ]),
  PlotTemplate('Business card front', 'Business', [
    TBox(15, 20, 8, 'bold', '{name}'),
    TBox(15, 35, 5, 'neat', 'Job title\nPhone\nEmail'),
  ]),
  PlotTemplate('Thank-you for your order', 'Business', [
    TBox(25, 30, 11, 'script', 'Thank you!'),
    TBox(25, 55, 6, 'hand', 'Thank you for your order, {name}.\nWe hope you love it.'),
  ]),
  PlotTemplate('Opening hours', 'Business', [
    TBox(25, 20, 10, 'bold', 'Opening hours'),
    TBox(25, 45, 7, 'neat', 'Sat - Thu   9:00 - 21:00\nFriday      14:00 - 22:00'),
  ]),
  PlotTemplate('Loyalty card', 'Business', [
    TBox(15, 15, 8, 'bold', 'Loyalty card'),
    TBox(15, 30, 7, 'neat', 'O  O  O  O  O\nO  O  O  O  O\n10th one free!'),
  ]),
  PlotTemplate('Delivery note', 'Business', [
    TBox(20, 15, 10, 'bold', 'Delivery note'),
    TBox(20, 40, 6, 'neat', 'To:\nAddress:\nDate:\n\nItems:\n\n\n\nReceived by:'),
  ]),
  PlotTemplate('Quote outline', 'Business', [
    TBox(20, 15, 10, 'bold', 'QUOTE'),
    TBox(20, 40, 6, 'neat', 'For:\nDate:\nValid for 30 days\n\nWork                                Cost\n\n\n\nTotal:'),
  ]),
  PlotTemplate('Sale sign', 'Business', [
    TBox(40, 60, 20, 'bold', 'SALE'),
    TBox(40, 100, 10, 'neat', 'Up to ___% off'),
  ]),
  PlotTemplate('Product label', 'Business', [
    TBox(15, 15, 8, 'bold', 'Product'),
    TBox(15, 30, 5, 'neat', 'Ingredients:\nWeight:\nBest before:\nMade by:'),
  ]),
  // Events
  PlotTemplate('Event programme', 'Events', [
    TBox(30, 20, 11, 'script', 'Programme'),
    TBox(25, 50, 6, 'neat', '6:00   Welcome\n6:30   Dinner\n7:30   Speeches\n8:00   Music\n9:30   Goodbye'),
  ]),
  PlotTemplate('Seating chart names', 'Events', [
    TBox(20, 15, 9, 'bold', 'Table 1'),
    TBox(20, 35, 6, 'neat', '1.\n2.\n3.\n4.\n5.\n6.\n7.\n8.'),
  ]),
  PlotTemplate('Name badge', 'Events', [
    TBox(15, 15, 7, 'neat', 'Hello, my name is'),
    TBox(15, 30, 12, 'script', '{name}'),
  ]),
  PlotTemplate('RSVP card', 'Events', [
    TBox(25, 20, 10, 'script', 'RSVP'),
    TBox(25, 45, 6, 'neat', 'Name(s):\n\n[ ] Will attend\n[ ] Sadly cannot\n\nNumber of guests:'),
  ]),
  PlotTemplate('Thank-you for coming', 'Events', [
    TBox(30, 40, 11, 'script', 'Thank you for coming'),
    TBox(30, 70, 6, 'hand', 'It meant so much to have you there.'),
  ]),
  PlotTemplate('Wedding table number', 'Events', [TBox(60, 60, 12, 'script', 'Table'), TBox(70, 90, 20, 'serif', '1')]),
  PlotTemplate('Graduation invitation', 'Events', [
    TBox(25, 30, 11, 'script', 'Graduation'),
    TBox(25, 60, 6, 'neat', 'Please join us to celebrate\n{name}\n\nDate:\nTime:\nPlace:'),
  ]),
  PlotTemplate('Bake sale sign', 'Events', [
    TBox(30, 30, 14, 'bold', 'Bake Sale'),
    TBox(30, 65, 7, 'hand', 'Cakes, cookies and more!\nAll money goes to'),
  ]),
  PlotTemplate('Car boot / yard sale sign', 'Events', [
    TBox(30, 30, 14, 'bold', 'Yard Sale'),
    TBox(30, 65, 8, 'neat', 'Saturday from 8 am\nThis way ->'),
  ]),
  PlotTemplate('Lost pet poster', 'Events', [
    TBox(30, 20, 16, 'bold', 'LOST'),
    TBox(25, 160, 7, 'neat', 'Name:\nLast seen:\nPlease call:'),
  ]),
  // School
  PlotTemplate('Spelling practice grid', 'School', [
    TBox(20, 15, 9, 'bold', 'Spelling practice'),
    TBox(20, 35, 6, 'neat', 'Word          Look, say, cover, write, check\n1.\n2.\n3.\n4.\n5.\n6.\n7.\n8.\n9.\n10.'),
  ]),
  PlotTemplate('Times table challenge', 'School', [
    TBox(20, 15, 9, 'bold', 'Times table challenge'),
    TBox(20, 35, 6, 'neat', 'Name:          Time:          Score:   / 30'),
  ]),
  PlotTemplate('Story mountain', 'School', [
    TBox(20, 15, 9, 'bold', 'Story mountain'),
    TBox(20, 35, 6, 'neat', 'Opening:\n\nBuild-up:\n\nProblem:\n\nResolution:\n\nEnding:'),
  ]),
  PlotTemplate('Character profile', 'School', [
    TBox(20, 15, 9, 'bold', 'Character profile'),
    TBox(20, 35, 6, 'neat', 'Name:\nAge:\nLooks like:\n\nPersonality:\n\nLikes:\nDislikes:\nBiggest wish:'),
  ]),
  PlotTemplate('Venn diagram labels', 'School', [
    TBox(30, 40, 7, 'bold', 'Group A'),
    TBox(130, 40, 7, 'bold', 'Group B'),
    TBox(85, 200, 6, 'neat', 'Both'),
  ]),
  PlotTemplate('Timeline', 'School', [
    TBox(20, 15, 9, 'bold', 'Timeline'),
    TBox(20, 140, 6, 'neat', '|-------|-------|-------|-------|-------|'),
  ]),
  PlotTemplate('Persuasive writing planner', 'School', [
    TBox(20, 15, 9, 'bold', 'I think that...'),
    TBox(20, 35, 6, 'neat', 'Reason 1:\n\nReason 2:\n\nReason 3:\n\nSome people say:\n\nIn conclusion:'),
  ]),
  PlotTemplate('Maths working page', 'School', [
    TBox(20, 15, 9, 'bold', 'Working out'),
    TBox(20, 35, 6, 'neat', 'Question:\n\n\nWhat I know:\n\n\nMy working:\n\n\n\n\nAnswer:'),
  ]),
  PlotTemplate('Homework diary', 'School', [
    TBox(20, 15, 9, 'bold', 'Homework'),
    TBox(20, 35, 6, 'neat', 'Subject       Task                        Due        Done'),
  ]),
  PlotTemplate('Behaviour chart', 'School', [
    TBox(20, 15, 9, 'bold', 'My great choices'),
    TBox(20, 35, 7, 'neat', 'Mon\nTue\nWed\nThu\nFri'),
  ]),
  PlotTemplate('Class rules', 'School', [
    TBox(30, 20, 11, 'script', 'Our class rules'),
    TBox(
      30,
      50,
      7,
      'hand',
      '1. Listen to each other\n2. Be kind\n3. Try your best\n4. Look after our things\n5. Have fun learning',
    ),
  ]),
  PlotTemplate('Self-assessment', 'School', [
    TBox(20, 15, 9, 'bold', 'How did I do?'),
    TBox(20, 35, 6, 'neat', 'I understood:\n\nI found it hard to:\n\nNext time I will:\n\nI feel:  :)  :|  :('),
  ]),
  PlotTemplate('Book quiz', 'School', [
    TBox(20, 15, 9, 'bold', 'Book quiz'),
    TBox(20, 35, 6, 'neat', 'Title:\n\n1.\n\n2.\n\n3.\n\n4.\n\n5.'),
  ]),
  PlotTemplate('Field trip form', 'School', [
    TBox(20, 15, 9, 'bold', 'Trip permission'),
    TBox(20, 35, 6, 'neat', 'My child {name} may go on the trip to\n\non\n\nEmergency phone:\nAllergies:\nSigned:'),
  ]),
  PlotTemplate('Certificate of reading', 'School', [
    TBox(30, 40, 11, 'serif', 'Super Reader'),
    TBox(30, 75, 12, 'script', '{name}'),
    TBox(30, 105, 6, 'neat', 'read every day this month!'),
  ]),
  // Home
  PlotTemplate('Wi-Fi sign', 'Home', [
    TBox(30, 30, 12, 'bold', 'Wi-Fi'),
    TBox(30, 55, 8, 'neat', 'Network:\nPassword:'),
  ]),
  PlotTemplate('Family calendar notes', 'Home', [
    TBox(20, 15, 9, 'bold', 'This week'),
    TBox(20, 35, 6, 'neat', 'Mum:\n\nDad:\n\nKids:\n\nAppointments:\n\nShopping:'),
  ]),
  PlotTemplate('Chore wheel names', 'Home', [
    TBox(20, 15, 9, 'bold', 'Chores'),
    TBox(20, 35, 7, 'neat', 'Dishes\nLaundry\nBins\nFloors\nTidy up\nPets'),
  ]),
  PlotTemplate('Home inventory', 'Home', [
    TBox(20, 15, 9, 'bold', 'Home inventory'),
    TBox(20, 35, 6, 'neat', 'Item                  Room          Bought        Value'),
  ]),
  PlotTemplate('Car log', 'Home', [
    TBox(20, 15, 9, 'bold', 'Car'),
    TBox(20, 35, 6, 'neat', 'Date        Km          Fuel / Service          Cost'),
  ]),
  PlotTemplate('Visitor log', 'Home', [
    TBox(20, 15, 9, 'bold', 'Visitors'),
    TBox(20, 35, 6, 'neat', 'Date        Name                    Time in    Time out'),
  ]),
  PlotTemplate('Packing list for a baby', 'Home', [
    TBox(20, 15, 9, 'bold', 'Baby bag'),
    TBox(
      20,
      35,
      6,
      'neat',
      '[ ] Nappies\n[ ] Wipes\n[ ] Spare clothes\n[ ] Bottle\n[ ] Milk\n[ ] Blanket\n[ ] Toy\n[ ] Cream',
    ),
  ]),
  PlotTemplate('Fridge note', 'Home', [
    TBox(15, 15, 8, 'hand', 'Back at'),
    TBox(15, 30, 6, 'hand', 'Dinner is in the fridge.\nLove you!'),
  ]),
  // Kids
  PlotTemplate('Kids chore chart', 'Kids', [
    TBox(20, 15, 10, 'bold', 'My jobs'),
    TBox(20, 40, 7, 'neat', '          Mon Tue Wed Thu Fri\nBed\nToys\nTeeth\nTable'),
  ]),
  PlotTemplate('Reading bingo', 'Kids', [
    TBox(20, 15, 10, 'bold', 'Reading bingo'),
    TBox(
      20,
      40,
      6,
      'neat',
      'Funny book  |  Animal book  |  Comic\nPoem  |  Read outside  |  Read to someone\nNew author  |  True story  |  Mystery',
    ),
  ]),
  PlotTemplate('Kindness challenge', 'Kids', [
    TBox(20, 15, 10, 'script', '30 days of kindness'),
    TBox(
      20,
      40,
      6,
      'hand',
      '1 Smile at someone\n2 Help at home\n3 Share a toy\n4 Write a thank-you\n5 Tidy up without being asked',
    ),
  ]),
  PlotTemplate('Summer bucket list', 'Kids', [
    TBox(20, 15, 10, 'script', 'Summer bucket list'),
    TBox(20, 40, 7, 'hand', '[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]'),
  ]),
  PlotTemplate('Birthday interview', 'Kids', [
    TBox(20, 15, 10, 'script', 'Birthday interview'),
    TBox(
      20,
      40,
      6,
      'hand',
      'I am ___ years old.\nMy best friend is\nMy favourite toy is\nI love to eat\nWhen I grow up I want to be',
    ),
  ]),
  PlotTemplate('Countdown chain tags', 'Kids', [
    TBox(20, 20, 9, 'bold', '10'),
    TBox(60, 20, 9, 'bold', '9'),
    TBox(100, 20, 9, 'bold', '8'),
    TBox(140, 20, 9, 'bold', '7'),
  ]),
  PlotTemplate('Monster colouring title', 'Kids', [
    TBox(40, 20, 12, 'bold', 'Draw a monster!'),
    TBox(40, 270, 5, 'neat', 'My monster is called'),
  ]),
  PlotTemplate('First day of school sign', 'Kids', [
    TBox(30, 40, 11, 'script', 'My first day of'),
    TBox(30, 70, 11, 'bold', 'Grade ___'),
    TBox(30, 110, 6, 'neat', 'I am ___ years old.\nMy teacher is'),
  ]),
  PlotTemplate('Last day of school sign', 'Kids', [
    TBox(30, 40, 11, 'script', 'My last day of'),
    TBox(30, 70, 11, 'bold', 'Grade ___'),
    TBox(30, 110, 6, 'neat', 'I learned to\nMy best memory is'),
  ]),
  // Craft
  PlotTemplate('Craft supply list', 'Craft', [
    TBox(20, 15, 9, 'bold', 'Craft supplies'),
    TBox(20, 35, 6, 'neat', '[ ] Card\n[ ] Glue\n[ ] Scissors\n[ ] Paint\n[ ] Brushes\n[ ] Ribbon\n[ ] Stickers'),
  ]),
  PlotTemplate('Knitting row counter', 'Craft', [
    TBox(20, 15, 9, 'bold', 'Row counter'),
    TBox(20, 35, 6, 'neat', 'Pattern:\nYarn:\nNeedles:\n\nRows: 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15'),
  ]),
  PlotTemplate('Handmade with love tag', 'Craft', [
    TBox(15, 20, 8, 'script', 'Handmade with love'),
    TBox(15, 35, 5, 'hand', 'by {name}'),
  ]),
  PlotTemplate('Project notes', 'Craft', [
    TBox(20, 15, 9, 'bold', 'Project'),
    TBox(20, 35, 6, 'neat', 'Started:\nFinished:\nMaterials:\n\nSteps:\n\n\nWhat I would change:'),
  ]),
  PlotTemplate('Sewing measurements', 'Craft', [
    TBox(20, 15, 9, 'bold', 'Measurements'),
    TBox(20, 35, 6, 'neat', 'Name:\nChest:\nWaist:\nHips:\nLength:\nSleeve:\nInside leg:'),
  ]),
  PlotTemplate('Card inside: blank lines', 'Craft', [
    TBox(
      25,
      160,
      6,
      'neat',
      '____________________________\n\n____________________________\n\n____________________________',
    ),
  ]),
  // Sports
  PlotTemplate('Running log', 'Sports', [
    TBox(20, 15, 9, 'bold', 'Running log'),
    TBox(20, 35, 6, 'neat', 'Date        Distance        Time        Felt'),
  ]),
  PlotTemplate('Training plan', 'Sports', [
    TBox(20, 15, 9, 'bold', 'Training plan'),
    TBox(20, 35, 6, 'neat', 'Mon:\nTue:\nWed:\nThu:\nFri:\nSat:\nSun: rest'),
  ]),
  PlotTemplate('Match report', 'Sports', [
    TBox(20, 15, 9, 'bold', 'Match report'),
    TBox(20, 35, 6, 'neat', 'Us:          Them:\nScore:\nScorers:\n\nBest moment:\n\nPlayer of the match:'),
  ]),
  PlotTemplate('Swimming badges', 'Sports', [
    TBox(20, 15, 9, 'bold', 'Swimming'),
    TBox(20, 35, 7, 'neat', '[ ] 5 m\n[ ] 10 m\n[ ] 25 m\n[ ] 50 m\n[ ] 100 m\n[ ] 200 m'),
  ]),
  PlotTemplate('Sports day events', 'Sports', [
    TBox(20, 15, 9, 'bold', 'Sports day'),
    TBox(20, 35, 6, 'neat', 'Sprint\nEgg and spoon\nSack race\nRelay\nTug of war\nLong jump'),
  ]),
  PlotTemplate('Golf scorecard', 'Sports', [
    TBox(20, 15, 9, 'bold', 'Scorecard'),
    TBox(20, 35, 6, 'neat', 'Hole  1  2  3  4  5  6  7  8  9   Out\nPar\nScore'),
  ]),
  // Faith
  PlotTemplate('Ramadan planner', 'Faith', [
    TBox(20, 15, 10, 'script', 'Ramadan planner'),
    TBox(
      20,
      40,
      6,
      'neat',
      'Day ___\n\n[ ] Fajr  [ ] Dhuhr  [ ] Asr  [ ] Maghrib  [ ] Isha\n[ ] Quran pages:\n[ ] Charity:\n[ ] Good deed:\n\nIftar:\nSuhoor:',
    ),
  ]),
  PlotTemplate('Fasting tracker', 'Faith', [
    TBox(20, 15, 10, 'bold', 'Fasting'),
    TBox(
      20,
      40,
      7,
      'neat',
      '1  2  3  4  5  6  7  8  9  10\n11 12 13 14 15 16 17 18 19 20\n21 22 23 24 25 26 27 28 29 30',
    ),
  ]),
  PlotTemplate('Dua list', 'Faith', [
    TBox(20, 15, 10, 'script', 'My duas'),
    TBox(20, 40, 7, 'hand', '1.\n\n2.\n\n3.\n\n4.\n\n5.'),
  ]),
  PlotTemplate('Charity log', 'Faith', [
    TBox(20, 15, 10, 'bold', 'Sadaqah'),
    TBox(20, 40, 6, 'neat', 'Date        Given to                    Amount'),
  ]),
  PlotTemplate('Good deeds jar labels', 'Faith', [
    TBox(20, 20, 8, 'script', 'Good deed'),
    TBox(110, 20, 8, 'script', 'Good deed'),
    TBox(20, 60, 8, 'script', 'Good deed'),
    TBox(110, 60, 8, 'script', 'Good deed'),
  ]),
  PlotTemplate('Eid to-do list', 'Faith', [
    TBox(20, 15, 10, 'script', 'Before Eid'),
    TBox(
      20,
      40,
      7,
      'neat',
      '[ ] Zakat al-Fitr\n[ ] New clothes\n[ ] Eidiya envelopes\n[ ] Sweets\n[ ] Visits\n[ ] Decorations',
    ),
  ]),
  // Health
  PlotTemplate('Blood pressure log', 'Health', [
    TBox(20, 15, 9, 'bold', 'Blood pressure'),
    TBox(20, 35, 6, 'neat', 'Date      Time      Top      Bottom      Pulse'),
  ]),
  PlotTemplate('Food diary', 'Health', [
    TBox(20, 15, 9, 'bold', 'Food diary'),
    TBox(20, 35, 6, 'neat', 'Breakfast:\n\nSnack:\n\nLunch:\n\nSnack:\n\nDinner:\n\nWater:  O O O O O O O O'),
  ]),
  PlotTemplate('Symptom tracker', 'Health', [
    TBox(20, 15, 9, 'bold', 'How I feel'),
    TBox(20, 35, 6, 'neat', 'Date        Symptom          How bad (1-10)        Notes'),
  ]),
  PlotTemplate('Allergy card', 'Health', [
    TBox(15, 15, 8, 'bold', 'Allergy alert'),
    TBox(15, 30, 6, 'neat', 'Name: {name}\nAllergic to:\nIn an emergency call:'),
  ]),
  PlotTemplate('Stretching routine', 'Health', [
    TBox(20, 15, 9, 'bold', 'Stretches'),
    TBox(
      20,
      35,
      6,
      'neat',
      '[ ] Neck rolls\n[ ] Shoulder rolls\n[ ] Side bends\n[ ] Hamstrings\n[ ] Calves\n[ ] Deep breaths',
    ),
  ]),
  PlotTemplate('Screen-free time log', 'Health', [
    TBox(20, 15, 9, 'bold', 'Screen-free time'),
    TBox(20, 35, 6, 'neat', 'Mon:\nTue:\nWed:\nThu:\nFri:\nSat:\nSun:'),
  ]),
  // Notes
  PlotTemplate('Cornell page with summary', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Topic:'),
    TBox(20, 240, 6, 'neat', 'Summary:'),
  ]),
  PlotTemplate('Daily top three', 'Notes', [
    TBox(20, 15, 10, 'script', 'Top three today'),
    TBox(20, 40, 8, 'hand', '1.\n\n2.\n\n3.'),
  ]),
  PlotTemplate('Idea page', 'Notes', [
    TBox(20, 15, 10, 'bold', 'Idea'),
    TBox(20, 40, 6, 'neat', 'What:\n\nWhy:\n\nWho for:\n\nFirst step:'),
  ]),
  PlotTemplate('Shopping list by shop', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Shops'),
    TBox(20, 35, 6, 'neat', 'Supermarket:\n\n\nPharmacy:\n\n\nHardware:\n\n\nOther:'),
  ]),
  PlotTemplate('Gift ideas', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Gift ideas'),
    TBox(20, 35, 6, 'neat', 'Who               Idea                     Budget'),
  ]),
  PlotTemplate('Contacts page', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Contacts'),
    TBox(20, 35, 6, 'neat', 'Name                    Phone                Email'),
  ]),
  PlotTemplate('Learning log', 'Notes', [
    TBox(20, 15, 9, 'bold', 'Today I learned'),
    TBox(20, 35, 6, 'neat', 'Date:\nTopic:\n\nThree facts:\n1.\n2.\n3.\n\nOne question:'),
  ]),
];

// --- Templates, generated by rule ---------------------------------------------------

/// A month as rows of day numbers, Monday first.
String monthGrid(int year, int month) {
  final first = DateTime(year, month, 1);
  final days = DateTime(year, month + 1, 0).day;
  final cells = [for (var i = 1; i < first.weekday; i++) '  ', for (var d = 1; d <= days; d++) '$d'.padLeft(2)];
  return [
    'Mo  Tu  We  Th  Fr  Sa  Su',
    for (var i = 0; i < cells.length; i += 7) cells.sublist(i, (i + 7).clamp(0, cells.length)).join('  '),
  ].join('\n');
}

List<PlotTemplate> _generated3() {
  final out = <PlotTemplate>[];
  // A month calendar with the real dates, 2026 to 2028.
  for (var y = 2026; y <= 2028; y++) {
    for (var m = 1; m <= 12; m++) {
      out.add(
        PlotTemplate('Calendar: ${kMonths[m - 1]} $y', 'Calendar', [
          TBox(20, 15, 12, 'script', '${kMonths[m - 1]} $y'),
          TBox(20, 45, 8, 'neat', monthGrid(y, m)),
          TBox(20, 150, 5, 'neat', 'Notes:'),
        ]),
      );
    }
  }
  // Four sheets for each round-3 word list.
  for (final w in kWordLists3.entries) {
    out
      ..add(
        PlotTemplate('Words: ${w.key}', 'Vocabulary', [
          TBox(20, 15, 9, 'bold', w.key),
          TBox(20, 35, 7, 'neat', w.value.join('\n')),
        ]),
      )
      ..add(
        PlotTemplate('Copy the words: ${w.key}', 'Vocabulary', [
          TBox(20, 15, 9, 'bold', 'Copy: ${w.key}'),
          TBox(20, 35, 7, 'neat', w.value.map((e) => '$e   ______________').join('\n')),
        ]),
      )
      ..add(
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
      )
      ..add(
        PlotTemplate('Flash cards: ${w.key}', 'Vocabulary', [
          for (final (i, word) in w.value.take(12).indexed)
            TBox(i.isEven ? 20 : 115, 20.0 + (i ~/ 2) * 45, 10, 'bold', word),
        ]),
      );
  }
  // Number bonds with the answers filled in, 5 to 20.
  for (var n = 5; n <= 20; n++) {
    out.add(
      PlotTemplate('Number bonds to $n (answers)', 'Maths', [
        TBox(20, 15, 9, 'bold', 'Number bonds to $n'),
        TBox(20, 35, n > 12 ? 5 : 7, 'neat', [for (var i = 0; i <= n; i++) '$i + ${n - i} = $n'].join('\n')),
      ]),
    );
  }
  // Multiplication squares 5 x 5 to 12 x 12.
  for (var n = 5; n <= 12; n++) {
    out.add(
      PlotTemplate('Multiplication square $n x $n', 'Maths', [
        TBox(15, 15, 9, 'bold', 'Times square $n x $n'),
        TBox(
          15,
          35,
          n > 9 ? 4 : 5,
          'neat',
          [
            for (var r = 1; r <= n; r++) [for (var c = 1; c <= n; c++) '${r * c}'.padLeft(3)].join(' '),
          ].join('\n'),
        ),
      ]),
    );
  }
  // One ready practice sheet per worksheet type (easy, a fixed set).
  final words = [for (final l in kWordLists.values) ...l];
  for (final (id, name) in kWorksheetTypes) {
    final w = makeWorksheet(id, count: 15, rng: math.Random(id.hashCode), words: words);
    out.add(
      PlotTemplate('Practice sheet: $name', 'Maths and words', [
        TBox(20, 15, 8, 'bold', '$name          Name:'),
        TBox(20, 32, 6, 'neat', w.questionText),
      ]),
    );
  }
  return out;
}

// --- Phrases ---------------------------------------------------------------------------

const _phrases3 = <String, List<String>>{
  'Symbols and arrows': [
    '->', '<-', '=>', '<=', '<->', '^', 'v', '>>', '<<', '-->', //
    '[x]', '[ ]', '[v]', '(1)', '(2)', '(3)', '#1', '+/-', '~', '...',
    '* * *', '(c)', '(TM)', '&', '@', '%', r'$', '#', '+', '=',
    '1/2', '1/4', '3/4', 'No.', 'x2', 'x3', '!!', '?!', ':-)', ';-)',
  ],
  'Weather': [
    'Sunny',
    'Partly cloudy',
    'Cloudy',
    'Rainy',
    'Windy',
    'Stormy',
    'Foggy',
    'Hot and humid',
    'Sandstorm',
    'Cool breeze', //
    'Today it is', 'Temperature:', 'Wear a hat!', 'Take an umbrella', 'Stay cool', 'Drink water', 'Clear skies',
    'Thunder and lightning', 'A lovely day', 'Weather report',
  ],
  'Classroom': [
    'Eyes on me.', 'Hands up to speak.', 'Line up quietly.', 'Tidy your table.', 'Pens down.', 'Turn to page', //
    'Work with a partner.', 'Group work', 'Silent reading', 'Show me on your whiteboard.', 'Check your work.',
    'Finished? Read a book.', 'Ask three before me.', 'Do now:', 'Learning objective:', 'Success criteria:',
    'Key words:', 'Starter', 'Plenary', 'Exit ticket', 'Homework due:', 'Bring your PE kit.', 'Library day',
    'Well done, everyone!', 'Star of the day', 'Helper of the day', 'Quiet corner', 'Book corner', 'Maths corner',
    'Lost property',
  ],
  'Sports': [
    'Go team!', 'Game on!', 'Good game!', 'Personal best!', 'Never give up.', 'Team spirit', 'Warm up first.', //
    'Stay hydrated.', 'Training day', 'Match day', 'Final score:', 'Player of the match', 'MVP', 'Champions!',
    'Ready, set, go!', 'Finish line', 'Half time', 'Full time', 'Extra time', 'Penalties',
  ],
  'Travel': [
    'Bon voyage!', 'Safe travels!', 'Wish you were here.', 'Greetings from', 'Passport:', 'Flight:', 'Gate:', //
    'Seat:', 'Hotel:', 'Check-in:', 'Check-out:', 'Booking ref:', 'Itinerary', 'Packing list', 'Adventure awaits!',
    'Home sweet home.', 'Road trip!', 'Holiday mode', 'Out exploring', 'Souvenirs',
  ],
  'Birthday messages': [
    'Hope your day is as special as you are.', 'Another trip around the sun!', 'Have a fantastic birthday!', //
    'Wishing you joy on your birthday.', 'Happy birthday to my best friend.', 'Cheers to another year!',
    'Eat cake, it is your birthday!', 'You are one in a million.', 'Have the best day ever!',
    'Sending birthday hugs.', 'Happy 1st birthday!', 'Happy 5th birthday!', 'Happy 10th birthday!',
    'Happy 18th birthday!', 'Happy 21st birthday!', 'Happy 30th birthday!', 'Happy 40th birthday!',
    'Happy 50th birthday!', 'Happy 60th birthday!', 'Happy 70th birthday!', 'Happy 80th birthday!',
    'Older and wiser!', 'Make a wish and blow!', 'Party time!', 'Birthday boy', 'Birthday girl',
  ],
  'Wedding': [
    'Congratulations on your wedding!', 'Wishing you a lifetime of happiness.', 'Mr and Mrs', 'Just married', //
    'Two hearts, one love.', 'Here\'s to love and laughter.', 'Mabrook!', 'Alf mabrook!',
    'With love on your wedding day', 'Best wishes to the happy couple.', 'Save the date', 'You are invited',
    'Bride', 'Groom', 'Our wedding',
  ],
  'Condolence': [
    'With deepest sympathy.', 'Thinking of you at this difficult time.', 'Sorry for your loss.', //
    'In loving memory', 'Forever in our hearts.', 'Sending love and strength.', 'Gone but never forgotten.',
    'May they rest in peace.', 'Inna lillahi wa inna ilayhi rajiun.', 'Allah yerhamo.', 'With heartfelt condolences.',
    'Here for you, always.',
  ],
  'Ramadan and Eid': [
    'Ramadan Mubarak!', 'Ramadan Kareem', 'Iftar time!', 'Suhoor', 'Taraweeh', 'Laylat al-Qadr', //
    'Eid Mubarak to you and your family.', 'Taqabbal Allahu minna wa minkum.', 'Eidiya', 'Eid prayer',
    'Happy Eid!', 'Blessed Eid!', 'Eid al-Fitr', 'Eid al-Adha', 'Hajj Mabroor', 'Umrah Mabroora',
    'Welcome, Ramadan', 'Fasting today', 'Zakat', 'Sadaqah',
  ],
  'Praise for kids': [
    'You did it!', 'Super star!', 'Awesome effort!', 'You worked so hard!', 'So proud of you!', 'Brilliant!', //
    'Fantastic job!', 'You are a great helper.', 'Great sharing!', 'Lovely listening!', 'Amazing reading!',
    'Wonderful writing!', 'Maths master!', 'Kind heart award', 'Tidy-up champion', 'Best try ever!',
    'You never gave up!', 'What a great idea!', 'Beautiful colouring!', 'You were so brave!',
    'Gold star!', 'High five!', 'Keep shining!', 'You make us smile!', 'Top work!',
  ],
  'Garden labels': [
    'Tomatoes', 'Cucumbers', 'Peppers', 'Chillies', 'Lettuce', 'Spinach', 'Carrots', 'Radishes', 'Beans', 'Peas', //
    'Courgettes', 'Aubergines', 'Okra', 'Strawberries', 'Basil', 'Mint', 'Parsley', 'Coriander', 'Rosemary',
    'Lavender', 'Roses', 'Jasmine', 'Bougainvillea', 'Sunflowers', 'Marigolds', 'Aloe vera', 'Lemon tree',
    'Date palm', 'Compost', 'Seedlings',
  ],
  'Workshop labels': [
    'Screws', 'Nails', 'Bolts', 'Nuts', 'Washers', 'Wall plugs', 'Hinges', 'Brackets', 'Drill bits', 'Sandpaper', //
    'Paint brushes', 'Rollers', 'Tape', 'Cable ties', 'Fuses', 'Extension leads', 'Spare keys', 'Glue gun',
    'Safety glasses', 'Gloves', 'Measuring tape', 'Spirit level', 'Pliers', 'Spanners', 'Screwdrivers',
  ],
  'Office labels': [
    'In tray', 'Out tray', 'To file', 'To sign', 'Urgent', 'Invoices', 'Receipts', 'Contracts', 'Personal', //
    'Projects', 'Ideas', 'Archive', 'Stationery', 'Printer paper', 'Envelopes', 'Stamps', 'Ink', 'Notebooks',
    'Chargers', 'Keep',
  ],
  'Health reminders': [
    'Take your medicine.', 'Drink a glass of water.', 'Time to stretch.', 'Go for a walk.', 'Eat a fruit.', //
    'Wash your hands.', 'Brush your teeth.', 'Lights out at', 'Breathe in, breathe out.', 'Rest your eyes.',
    'Stand up and move.', 'Vitamins', 'Doctor at', 'Dentist at', 'Refill prescription', 'Sleep well.',
    'Sun cream!', 'Check your posture.', 'Take a break.', 'Be kind to yourself.',
  ],
  'Thank-you lines': [
    'Thank you for your kindness.', 'Thank you for your help.', 'Thank you for the lovely gift.', //
    'Thank you for being there.', 'Thank you for a wonderful year.', 'Thank you for teaching me.',
    'Thanks a million!', 'Shukran!', 'Shukran jazeelan.', 'Jazakallah khair.', 'With grateful thanks,',
    'You made my day.', 'I could not have done it without you.', 'Thanks for the memories.', 'Much appreciated.',
    'Thank you, doctor.', 'Thank you, nurse.', 'Thank you, coach.', 'Thank you for coming.',
    'Thank you for the flowers.', 'Thank you for dinner.', 'Thank you for listening.', 'Thank you, neighbour.',
    'Thank you for your hospitality.', 'Thanks for everything!',
  ],
  'Study motivation': [
    'Study now, shine later.', 'One page at a time.', 'Focus mode on.', 'Practice, practice, practice.', //
    'You are closer than you think.', 'Do it for future you.', 'Mistakes mean learning.', 'Keep calm and revise.',
    'Small steps add up.', 'Dream it, plan it, do it.', 'Exams are just a chapter.', 'Breaks help you learn.',
    'Ask for help.', 'Read it, write it, say it.', 'Today\'s goal:', 'Pomodoro: 25 minutes', 'Revision timetable',
    'Formula sheet', 'Key facts', 'You\'ve got this.',
  ],
  'Everyday Arabic (in English letters)': [
    'Bismillah', 'Alhamdulillah', 'Mashallah', 'Inshallah', 'Subhanallah', 'Allahu akbar', 'Astaghfirullah', //
    'Jazakallah khair', 'Barakallahu feek', 'Ahlan wa sahlan', 'Marhaba', 'Sabah al-khair', 'Masa al-khair',
    'Tisbah ala khair', 'Shukran', 'Afwan', 'Yalla!', 'Habibi', 'Habibti', 'Ma\'a salama',
  ],
  'World proverbs': [
    'Fall seven times, stand up eight. (Japan)', 'The best time to plant a tree was twenty years ago. (China)', //
    'If you want to go fast, go alone; if you want to go far, go together. (Africa)',
    'Patience is the key to relief. (Arabic)', 'Trust in God, but tie your camel. (Arabic)',
    'A book is a garden carried in a pocket. (Arabic)', 'Little by little, the bird builds its nest. (France)',
    'No one is too old to learn. (Germany)', 'He who asks is a fool for five minutes. (China)',
    'Many small streams make a river. (Italy)', 'Smooth seas do not make skilful sailors. (Africa)',
    'A friend is known in time of need. (Arabic)', 'The eye sees, the hand reaches. (Arabic)',
    'Knowledge is a treasure. (Arabic)', 'After hardship comes ease. (Arabic)', 'Words are wind, deeds are rocks.',
    'Every journey starts with a step.', 'Where there is no wind, row.', 'Drop by drop, the lake fills.',
    'A tree is known by its fruit.', 'The sun will rise again.', 'Learn from the cradle to the grave.',
    'Seek knowledge, even as far as China.', 'Good neighbours are a blessing.', 'Sweet words open iron doors.',
    'A smile costs nothing.', 'He who plants kindness gathers love.', 'Hurry is from the devil, patience from God.',
    'Better a diamond with a flaw than a pebble without.', 'The tongue has no bones but breaks hearts.',
  ],
};
