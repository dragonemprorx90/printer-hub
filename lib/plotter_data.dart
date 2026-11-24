// Content for the plotter editor: paper sizes, a pen library, templates,
// text snippets and on-screen guides. Plain Dart (colours as ARGB ints) so it
// is easy to test and to list in docs/plotter-features.md.
//
// Everything is ASCII: the plot service's fonts only draw ASCII.
// ponytail: plain const lists; move to a JSON asset if users ever edit them.

import 'dart:math' as math;

import 'plotter_more3.dart';

part 'plotter_data2.dart';
part 'plotter_data3.dart';

/// A sheet that sits in the A4 tray at its back-left corner.
class PaperPreset {
  final String name, group;
  final double w, h; // mm, portrait
  const PaperPreset(this.name, this.group, this.w, this.h);
}

const kA4 = PaperPreset('A4 (fills the tray)', 'ISO', 210, 297);

/// Only sizes that fit the A4 tray one way or the other.
const kPapers = <PaperPreset>[
  kA4,
  PaperPreset('A5', 'ISO', 148, 210),
  PaperPreset('A6', 'ISO', 105, 148),
  PaperPreset('A7', 'ISO', 74, 105),
  PaperPreset('A8', 'ISO', 52, 74),
  PaperPreset('B5', 'ISO', 176, 250),
  PaperPreset('B6', 'ISO', 125, 176),
  PaperPreset('B7', 'ISO', 88, 125),
  PaperPreset('B8', 'ISO', 62, 88),
  PaperPreset('C5 envelope', 'Envelopes', 162, 229),
  PaperPreset('C6 envelope', 'Envelopes', 114, 162),
  PaperPreset('C7 envelope', 'Envelopes', 81, 114),
  PaperPreset('DL envelope', 'Envelopes', 110, 220),
  PaperPreset('#6 3/4 envelope', 'Envelopes', 92, 165),
  PaperPreset('#10 envelope', 'Envelopes', 105, 241),
  PaperPreset('Monarch envelope', 'Envelopes', 98, 191),
  PaperPreset('A2 envelope', 'Envelopes', 111, 146),
  PaperPreset('A7 envelope', 'Envelopes', 133, 184),
  PaperPreset('Half letter', 'US', 140, 216),
  PaperPreset('Quarter letter / A2 card', 'US', 108, 140),
  PaperPreset('A6 card (US)', 'US', 114, 159),
  PaperPreset('Index card 3x5', 'Cards', 76, 127),
  PaperPreset('Index card 4x6', 'Cards', 102, 152),
  PaperPreset('Index card 5x8', 'Cards', 127, 203),
  PaperPreset('US postcard', 'Cards', 89, 140),
  PaperPreset('Japanese postcard', 'Cards', 100, 148),
  PaperPreset('Photo 5x7', 'Cards', 127, 178),
  PaperPreset('Photo 3.5x5', 'Cards', 89, 127),
  PaperPreset('Business card (US)', 'Small', 51, 89),
  PaperPreset('Business card (EU)', 'Small', 55, 85),
  PaperPreset('Business card (Japan)', 'Small', 55, 91),
  PaperPreset('ID-1 card', 'Small', 54, 86),
  PaperPreset('Trading card', 'Small', 63, 88),
  PaperPreset('Bridge card', 'Small', 57, 89),
  PaperPreset('Mini card', 'Small', 44, 63),
  PaperPreset('Tarot card', 'Small', 70, 120),
  PaperPreset('Gift tag', 'Small', 50, 90),
  PaperPreset('Place card (folded face)', 'Small', 50, 95),
  PaperPreset('Label 63.5x38.1', 'Small', 38.1, 63.5),
  PaperPreset('Sticky note 76x76', 'Small', 76, 76),
  PaperPreset('Bookmark 50x150', 'Small', 50, 150),
  PaperPreset('Bookmark 2x6', 'Small', 51, 152),
  PaperPreset('Bookplate', 'Small', 76, 102),
  PaperPreset('Coaster', 'Square', 95, 95),
  PaperPreset('Square 100', 'Square', 100, 100),
  PaperPreset('Square 120 / CD insert', 'Square', 120, 120),
  PaperPreset('Square 5 in', 'Square', 127, 127),
  PaperPreset('Square 150', 'Square', 150, 150),
  PaperPreset('Square 6 in', 'Square', 152, 152),
  PaperPreset('Square 200', 'Square', 200, 200),
  PaperPreset('Composition book page', 'Notebooks', 190, 248),
  PaperPreset('Pocket notebook', 'Notebooks', 90, 140),
  PaperPreset('Traveler\'s notebook', 'Notebooks', 110, 210),
  PaperPreset('Passport notebook', 'Notebooks', 89, 124),
  ..._papers2,
  ..._papers3,
];

/// A pen in the library: a colour for the preview and the tip width.
class PenSpec {
  final String name;
  final int argb;
  final double tip; // mm
  final String notes;
  const PenSpec(this.name, this.argb, this.tip, [this.notes = '']);
}

const kPenPresets = <PenSpec>[
  PenSpec('Pilot G2 0.7 Black', 0xFF1B1B1F, 0.7, 'Gel; wet, let it dry before touching'),
  PenSpec('Pilot G2 0.7 Blue', 0xFF1E50D8, 0.7, 'Gel'),
  PenSpec('Pilot G2 0.7 Red', 0xFFD32F2F, 0.7, 'Gel'),
  PenSpec('Pilot G2 0.7 Green', 0xFF2E7D32, 0.7, 'Gel'),
  PenSpec('Pilot G2 0.38 Black', 0xFF1B1B1F, 0.38, 'Gel, extra fine'),
  PenSpec('Pilot Precise V5 Black', 0xFF1B1B1F, 0.5, 'Liquid ink rollerball'),
  PenSpec('Pilot Precise V5 Blue', 0xFF1E3FB8, 0.5, 'Liquid ink rollerball'),
  PenSpec('Pilot FriXion 0.7 Black', 0xFF2A2A2E, 0.7, 'Erasable with heat'),
  PenSpec('Pilot FriXion 0.7 Blue', 0xFF2853C9, 0.7, 'Erasable with heat'),
  PenSpec('Pilot FriXion 0.7 Red', 0xFFCF3A3A, 0.7, 'Erasable with heat'),
  PenSpec('Uni-ball Signo 0.38 Black', 0xFF151518, 0.38, 'Gel, fine and crisp'),
  PenSpec('Uni Jetstream 0.7 Black', 0xFF1B1B1F, 0.7, 'Hybrid ink, dries fast'),
  PenSpec('Uni Jetstream 0.7 Blue', 0xFF1C47C4, 0.7, 'Hybrid ink, dries fast'),
  PenSpec('Uni Pin 0.1 Black', 0xFF111111, 0.1, 'Fineliner'),
  PenSpec('Uni Pin 0.3 Black', 0xFF111111, 0.3, 'Fineliner'),
  PenSpec('Uni Pin 0.5 Black', 0xFF111111, 0.5, 'Fineliner'),
  PenSpec('Sakura Pigma Micron 005', 0xFF111111, 0.2, 'Archival fineliner'),
  PenSpec('Sakura Pigma Micron 01', 0xFF111111, 0.25, 'Archival fineliner'),
  PenSpec('Sakura Pigma Micron 03', 0xFF111111, 0.35, 'Archival fineliner'),
  PenSpec('Sakura Pigma Micron 05', 0xFF111111, 0.45, 'Archival fineliner'),
  PenSpec('Sakura Pigma Micron 08', 0xFF111111, 0.5, 'Archival fineliner'),
  PenSpec('Sakura Pigma Micron 05 Blue', 0xFF203A9A, 0.45, 'Archival fineliner'),
  PenSpec('Sakura Pigma Micron 05 Red', 0xFFC62828, 0.45, 'Archival fineliner'),
  PenSpec('Sakura Pigma Micron 05 Sepia', 0xFF6D4C41, 0.45, 'Archival fineliner'),
  PenSpec('Staedtler triplus 0.3 Black', 0xFF1B1B1F, 0.3, 'Fineliner'),
  PenSpec('Staedtler triplus 0.3 Blue', 0xFF1565C0, 0.3, 'Fineliner'),
  PenSpec('Staedtler triplus 0.3 Red', 0xFFE53935, 0.3, 'Fineliner'),
  PenSpec('Staedtler triplus 0.3 Green', 0xFF43A047, 0.3, 'Fineliner'),
  PenSpec('Staedtler triplus 0.3 Orange', 0xFFFB8C00, 0.3, 'Fineliner'),
  PenSpec('Staedtler triplus 0.3 Violet', 0xFF8E24AA, 0.3, 'Fineliner'),
  PenSpec('Staedtler triplus 0.3 Pink', 0xFFEC407A, 0.3, 'Fineliner'),
  PenSpec('Staedtler triplus 0.3 Light blue', 0xFF29B6F6, 0.3, 'Fineliner'),
  PenSpec('Staedtler triplus 0.3 Brown', 0xFF795548, 0.3, 'Fineliner'),
  PenSpec('Staedtler triplus 0.3 Yellow', 0xFFFDD835, 0.3, 'Fineliner; faint on white'),
  PenSpec('Stabilo point 88 Black', 0xFF1B1B1F, 0.4, 'Fineliner'),
  PenSpec('Stabilo point 88 Blue', 0xFF1E5BC6, 0.4, 'Fineliner'),
  PenSpec('Stabilo point 88 Red', 0xFFE0312F, 0.4, 'Fineliner'),
  PenSpec('Stabilo point 88 Green', 0xFF2E9E44, 0.4, 'Fineliner'),
  PenSpec('Stabilo point 88 Purple', 0xFF7B3FA0, 0.4, 'Fineliner'),
  PenSpec('Stabilo point 88 Orange', 0xFFF57C00, 0.4, 'Fineliner'),
  PenSpec('Stabilo point 88 Pink', 0xFFF06292, 0.4, 'Fineliner'),
  PenSpec('Stabilo point 88 Turquoise', 0xFF00ACC1, 0.4, 'Fineliner'),
  PenSpec('Stabilo point 88 Lime', 0xFF9CCC65, 0.4, 'Fineliner'),
  PenSpec('Stabilo point 88 Brown', 0xFF8D6E63, 0.4, 'Fineliner'),
  PenSpec('BIC Cristal Black', 0xFF26262B, 0.4, 'Ballpoint; press a bit harder (lower Z)'),
  PenSpec('BIC Cristal Blue', 0xFF233F9E, 0.4, 'Ballpoint; press a bit harder (lower Z)'),
  PenSpec('BIC Cristal Red', 0xFFC62828, 0.4, 'Ballpoint'),
  PenSpec('BIC Cristal Green', 0xFF2E7D32, 0.4, 'Ballpoint'),
  PenSpec('Sharpie Fine Black', 0xFF111111, 1.0, 'Marker; bleeds on thin paper'),
  PenSpec('Sharpie Fine Blue', 0xFF1A3FA8, 1.0, 'Marker'),
  PenSpec('Sharpie Fine Red', 0xFFD32F2F, 1.0, 'Marker'),
  PenSpec('Sharpie Fine Green', 0xFF2E7D32, 1.0, 'Marker'),
  PenSpec('Sharpie Fine Purple', 0xFF6A1B9A, 1.0, 'Marker'),
  PenSpec('Sharpie Fine Orange', 0xFFEF6C00, 1.0, 'Marker'),
  PenSpec('Sharpie Ultra Fine Black', 0xFF111111, 0.5, 'Marker'),
  PenSpec('Faber-Castell Pitt S Black', 0xFF111111, 0.3, 'India ink fineliner'),
  PenSpec('Faber-Castell Pitt F Black', 0xFF111111, 0.5, 'India ink fineliner'),
  PenSpec('Copic Multiliner 0.3', 0xFF111111, 0.3, 'Fineliner'),
  PenSpec('Sakura Gelly Roll 08 White', 0xFFF5F5F5, 0.4, 'For dark paper (preview shows it light)'),
  PenSpec('Sakura Gelly Roll Metallic Gold', 0xFFC9A227, 0.4, 'For dark paper'),
  PenSpec('Sakura Gelly Roll Metallic Silver', 0xFFB0B4BA, 0.4, 'For dark paper'),
  PenSpec('Pentel EnerGel 0.7 Black', 0xFF1B1B1F, 0.7, 'Gel, fast drying'),
  PenSpec('Pentel EnerGel 0.7 Blue', 0xFF1E4BD2, 0.7, 'Gel, fast drying'),
  PenSpec('Pentel Sign Pen Black', 0xFF111111, 0.8, 'Fibre tip'),
  PenSpec('Pentel Touch Brush Black', 0xFF111111, 1.0, 'Brush tip; keep the lift high'),
  PenSpec('Tombow Fudenosuke Hard Black', 0xFF111111, 0.8, 'Brush tip'),
  PenSpec('Zebra Sarasa 0.5 Black', 0xFF1B1B1F, 0.5, 'Gel'),
  PenSpec('Zebra Sarasa 0.5 Blue', 0xFF1F4FC9, 0.5, 'Gel'),
  PenSpec('Zebra Sarasa 0.5 Red', 0xFFD32F2F, 0.5, 'Gel'),
  PenSpec('Muji Gel 0.5 Black', 0xFF1B1B1F, 0.5, 'Gel'),
  PenSpec('Posca PC-1M White', 0xFFF7F7F7, 1.0, 'Paint marker for dark paper'),
  PenSpec('Posca PC-1M Black', 0xFF111111, 1.0, 'Paint marker'),
  PenSpec('Pencil HB in a holder', 0xFF5F6368, 0.5, 'Light lines; press harder'),
  PenSpec('Mechanical pencil 0.5 HB', 0xFF5F6368, 0.5, 'Light lines, erasable'),
  PenSpec('Crayola Supertip Black', 0xFF1B1B1F, 1.2, 'Washable marker'),
  PenSpec('Crayola Supertip Red', 0xFFE53935, 1.2, 'Washable marker'),
  PenSpec('Crayola Supertip Blue', 0xFF1E88E5, 1.2, 'Washable marker'),
  PenSpec('Crayola Supertip Green', 0xFF43A047, 1.2, 'Washable marker'),
  PenSpec('Highlighter Yellow', 0xFFFFEB3B, 4.0, 'Chisel tip; use for fills'),
  ..._pens2,
  ..._pens3,
];

/// One text box of a template, in mm on the A4 tray.
class TBox {
  final double x, y, em;
  final String style, text;
  final double? width;
  const TBox(this.x, this.y, this.em, this.style, this.text, [this.width]);
}

class PlotTemplate {
  final String name, category;
  final List<TBox> boxes;
  const PlotTemplate(this.name, this.category, this.boxes);
}

const _handTemplates = <PlotTemplate>[
  // Cards: an A5 folded card's front is the bottom half of A4 in portrait.
  PlotTemplate('Birthday card', 'Cards', [
    TBox(30, 60, 14, 'script', 'Happy Birthday!'),
    TBox(30, 100, 7, 'hand', 'Wishing you a wonderful year ahead.\nWith love,'),
  ]),
  PlotTemplate('Birthday card for a child', 'Cards', [
    TBox(30, 50, 16, 'bold', 'Happy Birthday!'),
    TBox(30, 95, 8, 'neat', 'You are a whole year older!\nHave the best day ever.'),
  ]),
  PlotTemplate('Thank-you card', 'Cards', [
    TBox(35, 60, 14, 'script', 'Thank You'),
    TBox(30, 100, 7, 'hand', 'Thank you so much for everything.\nIt meant a lot to me.'),
  ]),
  PlotTemplate('Get well soon card', 'Cards', [
    TBox(30, 60, 13, 'script', 'Get Well Soon'),
    TBox(30, 100, 7, 'hand', 'Thinking of you and hoping you feel\nbetter every day.'),
  ]),
  PlotTemplate('Congratulations card', 'Cards', [
    TBox(25, 60, 12, 'script', 'Congratulations!'),
    TBox(30, 100, 7, 'hand', 'So proud of you. Well done!'),
  ]),
  PlotTemplate('Wedding card', 'Cards', [
    TBox(30, 55, 12, 'script', 'On Your Wedding Day'),
    TBox(30, 95, 7, 'hand', 'Wishing you both a lifetime of love\nand happiness together.'),
  ]),
  PlotTemplate('New baby card', 'Cards', [
    TBox(30, 60, 13, 'script', 'Welcome, Little One'),
    TBox(30, 100, 7, 'hand', 'Congratulations on your new arrival!'),
  ]),
  PlotTemplate('Sympathy card', 'Cards', [
    TBox(30, 60, 11, 'serif', 'With Sympathy'),
    TBox(30, 95, 7, 'hand', 'Thinking of you at this difficult time.\nWith love and deepest sympathy.'),
  ]),
  PlotTemplate('Graduation card', 'Cards', [
    TBox(30, 55, 12, 'script', 'Happy Graduation'),
    TBox(30, 95, 7, 'hand', 'The future is yours. Congratulations!'),
  ]),
  PlotTemplate('Holiday card', 'Cards', [
    TBox(30, 60, 12, 'script', 'Season\'s Greetings'),
    TBox(30, 95, 7, 'hand', 'Warm wishes for the holidays\nand a happy new year.'),
  ]),
  PlotTemplate('Valentine card', 'Cards', [
    TBox(35, 60, 13, 'script', 'Be Mine'),
    TBox(30, 95, 7, 'hand', 'Happy Valentine\'s Day.'),
  ]),
  PlotTemplate('Mother\'s Day card', 'Cards', [
    TBox(25, 60, 12, 'script', 'Happy Mother\'s Day'),
    TBox(30, 95, 7, 'hand', 'Thank you for everything, Mum.\nI love you.'),
  ]),
  PlotTemplate('Father\'s Day card', 'Cards', [
    TBox(25, 60, 12, 'script', 'Happy Father\'s Day'),
    TBox(30, 95, 7, 'hand', 'Thank you for everything, Dad.\nI love you.'),
  ]),
  PlotTemplate('Anniversary card', 'Cards', [
    TBox(30, 60, 12, 'script', 'Happy Anniversary'),
    TBox(30, 95, 7, 'hand', 'Here\'s to many more years together.'),
  ]),
  PlotTemplate('Good luck card', 'Cards', [
    TBox(40, 60, 14, 'script', 'Good Luck!'),
    TBox(30, 100, 7, 'hand', 'You\'ve got this. Rooting for you!'),
  ]),
  PlotTemplate('Welcome card', 'Cards', [
    TBox(40, 60, 14, 'script', 'Welcome!'),
    TBox(30, 100, 7, 'hand', 'So glad to have you here.'),
  ]),
  PlotTemplate('Farewell card', 'Cards', [
    TBox(30, 60, 12, 'script', 'Sorry You\'re Leaving'),
    TBox(30, 95, 7, 'hand', 'We will miss you. Best of luck\nin everything that comes next.'),
  ]),
  PlotTemplate('Retirement card', 'Cards', [
    TBox(30, 60, 12, 'script', 'Happy Retirement'),
    TBox(30, 95, 7, 'hand', 'Enjoy every moment of it!'),
  ]),
  PlotTemplate('Eid card', 'Cards', [
    TBox(40, 60, 14, 'script', 'Eid Mubarak'),
    TBox(30, 100, 7, 'hand', 'Wishing you and your family peace,\njoy and blessings.'),
  ]),
  PlotTemplate('Ramadan card', 'Cards', [
    TBox(30, 60, 13, 'script', 'Ramadan Kareem'),
    TBox(30, 100, 7, 'hand', 'Wishing you a blessed month.'),
  ]),
  PlotTemplate('New Year card', 'Cards', [
    TBox(30, 60, 13, 'script', 'Happy New Year'),
    TBox(30, 100, 7, 'hand', 'Wishing you health and happiness\nin the year ahead.'),
  ]),
  PlotTemplate('Thinking of you card', 'Cards', [
    TBox(30, 60, 12, 'script', 'Thinking of You'),
    TBox(30, 95, 7, 'hand', 'Just a note to say I care.'),
  ]),
  PlotTemplate('Teacher thank-you card', 'Cards', [
    TBox(25, 60, 12, 'script', 'Thank You, Teacher'),
    TBox(30, 95, 7, 'hand', 'Thank you for a brilliant year\nand for all your help.'),
  ]),
  PlotTemplate('Inside of a card (message only)', 'Cards', [TBox(25, 170, 7, 'hand', 'Dear ,\n\n\n\nWith love,')]),
  PlotTemplate('Postcard back', 'Cards', [
    TBox(10, 10, 6, 'hand', 'Greetings from', 85),
    TBox(110, 30, 5, 'neat', 'Name\nStreet\nCity\nCountry', 90),
  ]),
  // Lists and planning.
  PlotTemplate('To-do list', 'Lists', [
    TBox(20, 20, 10, 'bold', 'To Do'),
    TBox(20, 45, 7, 'neat', '[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]\n[ ]'),
  ]),
  PlotTemplate('Shopping list', 'Lists', [
    TBox(20, 20, 10, 'bold', 'Shopping'),
    TBox(20, 45, 7, 'neat', 'Fruit and veg:\n\n\nDairy:\n\n\nBakery:\n\n\nOther:'),
  ]),
  PlotTemplate('Packing list', 'Lists', [
    TBox(20, 20, 10, 'bold', 'Packing List'),
    TBox(
      20,
      45,
      7,
      'neat',
      '[ ] Passport\n[ ] Tickets\n[ ] Phone charger\n[ ] Toothbrush\n[ ] Clothes\n[ ] Medicine\n[ ] Keys\n[ ] Wallet',
    ),
  ]),
  PlotTemplate('Weekly meal plan', 'Lists', [
    TBox(20, 20, 10, 'bold', 'Meal Plan'),
    TBox(20, 45, 7, 'neat', 'Monday:\n\nTuesday:\n\nWednesday:\n\nThursday:\n\nFriday:\n\nSaturday:\n\nSunday:'),
  ]),
  PlotTemplate('Weekly planner', 'Lists', [
    TBox(20, 15, 10, 'bold', 'This Week'),
    TBox(20, 40, 6, 'neat', 'Mon\n\n\nTue\n\n\nWed\n\n\nThu\n\n\nFri\n\n\nSat\n\n\nSun'),
  ]),
  PlotTemplate('Daily planner', 'Lists', [
    TBox(20, 15, 10, 'bold', 'Today'),
    TBox(
      20,
      40,
      6,
      'neat',
      '7:00\n8:00\n9:00\n10:00\n11:00\n12:00\n13:00\n14:00\n15:00\n16:00\n17:00\n18:00\n19:00\n20:00\n\nTop three:\n1.\n2.\n3.',
    ),
  ]),
  PlotTemplate('Reading log', 'Lists', [
    TBox(20, 20, 10, 'bold', 'Reading Log'),
    TBox(20, 45, 6, 'neat', 'Date        Book        Pages        Minutes'),
  ]),
  PlotTemplate('Habit tracker', 'Lists', [
    TBox(20, 20, 10, 'bold', 'Habit Tracker'),
    TBox(20, 45, 6, 'neat', 'Habit            M  T  W  T  F  S  S\n\n\n\n\n'),
  ]),
  PlotTemplate('Chore chart', 'Lists', [
    TBox(20, 20, 10, 'bold', 'Chores'),
    TBox(20, 45, 6, 'neat', 'Job                 Who            Done\nDishes\nLaundry\nBins\nVacuum\nTidy room'),
  ]),
  PlotTemplate('Birthday list', 'Lists', [
    TBox(20, 20, 10, 'bold', 'Birthdays'),
    TBox(20, 45, 6, 'neat', 'Jan\n\nFeb\n\nMar\n\nApr\n\nMay\n\nJun\n\nJul\n\nAug\n\nSep\n\nOct\n\nNov\n\nDec'),
  ]),
  PlotTemplate('Goals', 'Lists', [
    TBox(20, 20, 10, 'bold', 'My Goals'),
    TBox(20, 45, 7, 'neat', 'This week:\n\n\nThis month:\n\n\nThis year:'),
  ]),
  PlotTemplate('Gratitude page', 'Lists', [
    TBox(20, 20, 10, 'script', 'Today I am grateful for'),
    TBox(20, 50, 7, 'hand', '1.\n\n2.\n\n3.'),
  ]),
  PlotTemplate('Phone numbers', 'Lists', [
    TBox(20, 20, 10, 'bold', 'Important Numbers'),
    TBox(20, 45, 7, 'neat', 'Emergency:\nDoctor:\nSchool:\nWork:\nNeighbour:'),
  ]),
  PlotTemplate('Recipe card', 'Lists', [
    TBox(15, 15, 9, 'serif', 'Recipe:'),
    TBox(15, 35, 6, 'neat', 'Serves:        Time:\n\nIngredients:\n\n\n\n\nMethod:'),
  ]),
  // School.
  PlotTemplate('Name and date header', 'School', [TBox(20, 15, 6, 'hand', 'Name:                              Date:')]),
  PlotTemplate('Homework header', 'School', [
    TBox(20, 15, 6, 'hand', 'Name:                    Class:            Date:'),
    TBox(20, 30, 8, 'neat', 'Homework'),
  ]),
  PlotTemplate('Worksheet header', 'School', [
    TBox(20, 15, 6, 'neat', 'Name:                    Class:            Date:'),
    TBox(20, 30, 9, 'bold', 'Worksheet'),
    TBox(20, 45, 5, 'neat', 'Instructions:'),
  ]),
  PlotTemplate('Essay title page', 'School', [
    TBox(30, 100, 12, 'serif', 'Essay Title'),
    TBox(30, 140, 7, 'neat', 'Name\nClass\nTeacher\nDate'),
  ]),
  PlotTemplate('Lab report header', 'School', [
    TBox(20, 15, 9, 'bold', 'Lab Report'),
    TBox(20, 32, 6, 'neat', 'Aim:\n\nHypothesis:\n\nMaterials:\n\n\nMethod:\n\n\n\nResults:\n\n\n\nConclusion:'),
  ]),
  PlotTemplate('Book report', 'School', [
    TBox(20, 15, 9, 'bold', 'Book Report'),
    TBox(
      20,
      32,
      6,
      'neat',
      'Title:\nAuthor:\nMain characters:\n\nSetting:\n\nWhat happened:\n\n\n\nMy favourite part:\n\n\nRating:  1  2  3  4  5',
    ),
  ]),
  PlotTemplate('Spelling test', 'School', [
    TBox(20, 15, 9, 'bold', 'Spelling Test'),
    TBox(20, 32, 7, 'neat', '1.\n2.\n3.\n4.\n5.\n6.\n7.\n8.\n9.\n10.'),
  ]),
  PlotTemplate('Maths test header', 'School', [
    TBox(20, 15, 9, 'bold', 'Maths Test'),
    TBox(20, 32, 6, 'neat', 'Name:                    Date:                Score:     /'),
  ]),
  PlotTemplate('Vocabulary sheet', 'School', [
    TBox(20, 15, 9, 'bold', 'Vocabulary'),
    TBox(20, 32, 6, 'neat', 'Word              Meaning                    Sentence'),
  ]),
  PlotTemplate('Cornell notes header', 'School', [
    TBox(20, 15, 6, 'neat', 'Topic:                         Date:'),
    TBox(20, 30, 6, 'neat', 'Questions'),
    TBox(80, 30, 6, 'neat', 'Notes'),
    TBox(20, 250, 6, 'neat', 'Summary:'),
  ]),
  PlotTemplate('Exam cover sheet', 'School', [
    TBox(30, 60, 12, 'serif', 'Examination'),
    TBox(30, 100, 7, 'neat', 'Subject:\nName:\nCandidate number:\nDate:\nTime allowed:'),
  ]),
  PlotTemplate('Timetable', 'School', [
    TBox(20, 15, 9, 'bold', 'Timetable'),
    TBox(20, 32, 5, 'neat', '        Mon      Tue      Wed      Thu      Fri\n1\n\n2\n\n3\n\n4\n\n5\n\n6'),
  ]),
  PlotTemplate('Revision checklist', 'School', [
    TBox(20, 15, 9, 'bold', 'Revision'),
    TBox(20, 32, 6, 'neat', 'Topic                       Red   Amber   Green'),
  ]),
  PlotTemplate('Science diagram labels', 'School', [
    TBox(20, 15, 9, 'bold', 'Diagram'),
    TBox(20, 250, 6, 'neat', 'Labels:  A                B                C'),
  ]),
  PlotTemplate('Story planner', 'School', [
    TBox(20, 15, 9, 'bold', 'Story Planner'),
    TBox(20, 32, 6, 'neat', 'Title:\n\nCharacters:\n\n\nSetting:\n\n\nBeginning:\n\n\nMiddle:\n\n\nEnd:'),
  ]),
  PlotTemplate('Letter writing frame', 'School', [
    TBox(130, 20, 5, 'neat', 'Address\n\n\nDate'),
    TBox(20, 60, 6, 'hand', 'Dear ,\n\n\n\n\n\n\n\nYours sincerely,'),
  ]),
  PlotTemplate('Permission slip', 'School', [
    TBox(20, 20, 9, 'bold', 'Permission Slip'),
    TBox(20, 40, 6, 'neat', 'I give permission for\nto take part in\non\n\nParent or carer:\nSignature:\nPhone:'),
  ]),
  PlotTemplate('Absence note', 'School', [
    TBox(20, 20, 6, 'hand', 'Dear Teacher,\n\nPlease excuse\nfrom school on\nbecause\n\nThank you,'),
  ]),
  // Labels and tags.
  PlotTemplate('File folder labels', 'Labels', [
    TBox(20, 20, 7, 'neat', 'Bills'),
    TBox(20, 45, 7, 'neat', 'Receipts'),
    TBox(20, 70, 7, 'neat', 'Insurance'),
    TBox(20, 95, 7, 'neat', 'School'),
    TBox(20, 120, 7, 'neat', 'Medical'),
  ]),
  PlotTemplate('Pantry jar labels', 'Labels', [
    TBox(20, 20, 10, 'script', 'Flour'),
    TBox(110, 20, 10, 'script', 'Sugar'),
    TBox(20, 60, 10, 'script', 'Rice'),
    TBox(110, 60, 10, 'script', 'Pasta'),
    TBox(20, 100, 10, 'script', 'Oats'),
    TBox(110, 100, 10, 'script', 'Coffee'),
  ]),
  PlotTemplate('Spice labels', 'Labels', [
    TBox(15, 20, 6, 'neat', 'Cumin'),
    TBox(75, 20, 6, 'neat', 'Paprika'),
    TBox(135, 20, 6, 'neat', 'Turmeric'),
    TBox(15, 45, 6, 'neat', 'Cinnamon'),
    TBox(75, 45, 6, 'neat', 'Oregano'),
    TBox(135, 45, 6, 'neat', 'Pepper'),
  ]),
  PlotTemplate('Moving box labels', 'Labels', [
    TBox(20, 20, 14, 'bold', 'KITCHEN'),
    TBox(20, 70, 14, 'bold', 'BEDROOM'),
    TBox(20, 120, 14, 'bold', 'BATHROOM'),
    TBox(20, 170, 14, 'bold', 'FRAGILE'),
  ]),
  PlotTemplate('Freezer labels', 'Labels', [TBox(20, 20, 7, 'neat', 'Contents:\nDate frozen:\nUse by:')]),
  PlotTemplate('Return address labels', 'Labels', [
    TBox(15, 15, 4, 'neat', 'Name\nStreet\nCity Postcode'),
    TBox(110, 15, 4, 'neat', 'Name\nStreet\nCity Postcode'),
    TBox(15, 50, 4, 'neat', 'Name\nStreet\nCity Postcode'),
    TBox(110, 50, 4, 'neat', 'Name\nStreet\nCity Postcode'),
  ]),
  PlotTemplate('Gift tags', 'Labels', [
    TBox(15, 20, 7, 'script', 'To:\nFrom:'),
    TBox(110, 20, 7, 'script', 'To:\nFrom:'),
    TBox(15, 70, 7, 'script', 'To:\nFrom:'),
    TBox(110, 70, 7, 'script', 'To:\nFrom:'),
  ]),
  PlotTemplate('Name tags', 'Labels', [
    TBox(15, 20, 6, 'bold', 'HELLO my name is'),
    TBox(110, 20, 6, 'bold', 'HELLO my name is'),
    TBox(15, 80, 6, 'bold', 'HELLO my name is'),
    TBox(110, 80, 6, 'bold', 'HELLO my name is'),
  ]),
  PlotTemplate('Place cards', 'Labels', [
    TBox(20, 30, 10, 'script', 'Guest'),
    TBox(115, 30, 10, 'script', 'Guest'),
    TBox(20, 90, 10, 'script', 'Guest'),
    TBox(115, 90, 10, 'script', 'Guest'),
  ]),
  PlotTemplate('Bookplate', 'Labels', [
    TBox(40, 40, 10, 'script', 'Ex Libris'),
    TBox(40, 70, 7, 'serif', 'This book belongs to'),
  ]),
  PlotTemplate('Bookmark', 'Labels', [TBox(15, 20, 8, 'script', 'Keep\nReading', 40)]),
  PlotTemplate('Plant markers', 'Labels', [
    TBox(15, 20, 7, 'neat', 'Basil'),
    TBox(70, 20, 7, 'neat', 'Mint'),
    TBox(125, 20, 7, 'neat', 'Tomato'),
    TBox(15, 50, 7, 'neat', 'Chilli'),
    TBox(70, 50, 7, 'neat', 'Parsley'),
    TBox(125, 50, 7, 'neat', 'Lettuce'),
  ]),
  PlotTemplate('Cable labels', 'Labels', [
    TBox(15, 20, 4, 'neat', 'TV'),
    TBox(50, 20, 4, 'neat', 'Router'),
    TBox(85, 20, 4, 'neat', 'Laptop'),
    TBox(120, 20, 4, 'neat', 'Phone'),
    TBox(155, 20, 4, 'neat', 'Lamp'),
  ]),
  PlotTemplate('Kids\' storage labels', 'Labels', [
    TBox(20, 20, 10, 'bold', 'LEGO'),
    TBox(110, 20, 10, 'bold', 'BOOKS'),
    TBox(20, 60, 10, 'bold', 'ART'),
    TBox(110, 60, 10, 'bold', 'GAMES'),
  ]),
  PlotTemplate('Envelope address', 'Labels', [
    TBox(15, 15, 4, 'neat', 'From:\nName\nStreet\nCity'),
    TBox(70, 50, 7, 'hand', 'Name\nStreet\nCity\nPostcode'),
  ]),
  // Signs.
  PlotTemplate('Do not disturb', 'Signs', [TBox(20, 100, 16, 'bold', 'DO NOT\nDISTURB')]),
  PlotTemplate('Welcome sign', 'Signs', [TBox(30, 110, 20, 'script', 'Welcome')]),
  PlotTemplate('Quiet please', 'Signs', [TBox(20, 110, 16, 'bold', 'QUIET\nPLEASE')]),
  PlotTemplate('Back in 5 minutes', 'Signs', [TBox(20, 110, 14, 'neat', 'Back in\n5 minutes')]),
  PlotTemplate('Open', 'Signs', [TBox(40, 120, 24, 'bold', 'OPEN')]),
  PlotTemplate('Closed', 'Signs', [TBox(25, 120, 24, 'bold', 'CLOSED')]),
  PlotTemplate('Wet paint', 'Signs', [TBox(25, 120, 20, 'bold', 'WET\nPAINT')]),
  PlotTemplate('Please close the door', 'Signs', [TBox(20, 110, 14, 'neat', 'Please close\nthe door')]),
  PlotTemplate('Shoes off please', 'Signs', [TBox(20, 110, 14, 'neat', 'Shoes off,\nplease')]),
  PlotTemplate('Wi-Fi card', 'Signs', [
    TBox(20, 30, 10, 'bold', 'Wi-Fi'),
    TBox(20, 55, 7, 'neat', 'Network:\nPassword:'),
  ]),
  PlotTemplate('Out of order', 'Signs', [TBox(25, 120, 18, 'bold', 'OUT OF\nORDER')]),
  PlotTemplate('Meeting in progress', 'Signs', [TBox(20, 110, 14, 'neat', 'Meeting in\nprogress')]),
  PlotTemplate('Exam in progress', 'Signs', [TBox(20, 110, 14, 'bold', 'EXAM IN\nPROGRESS\nQuiet please')]),
  PlotTemplate('Private', 'Signs', [TBox(30, 120, 20, 'bold', 'PRIVATE')]),
  PlotTemplate('Keep out', 'Signs', [TBox(25, 120, 20, 'bold', 'KEEP OUT')]),
  PlotTemplate('Home sweet home', 'Signs', [TBox(25, 110, 16, 'script', 'Home\nSweet Home')]),
  PlotTemplate('Room name sign', 'Signs', [TBox(25, 120, 18, 'script', 'Name\'s Room')]),
  // Letters.
  PlotTemplate('Formal letter', 'Letters', [
    TBox(130, 20, 5, 'neat', 'Your address\n\n\n\nDate'),
    TBox(20, 55, 5, 'neat', 'Their name\nTheir address'),
    TBox(20, 90, 6, 'hand', 'Dear Sir or Madam,\n\n\n\n\n\n\n\nYours faithfully,'),
  ]),
  PlotTemplate('Informal letter', 'Letters', [
    TBox(130, 20, 5, 'hand', 'Date'),
    TBox(20, 40, 6, 'hand', 'Dear ,\n\nHow are you? \n\n\n\n\n\nLove,'),
  ]),
  PlotTemplate('Thank-you letter', 'Letters', [
    TBox(20, 30, 6, 'hand', 'Dear ,\n\nThank you so much for\n\nIt was so kind of you.\n\nWith thanks,'),
  ]),
  PlotTemplate('Cover letter outline', 'Letters', [
    TBox(130, 20, 5, 'neat', 'Your name\nEmail\nPhone\n\nDate'),
    TBox(
      20,
      60,
      6,
      'neat',
      'Dear Hiring Manager,\n\nI am writing to apply for\n\n\nIn my last role\n\n\nI would welcome the chance to\n\nYours sincerely,',
    ),
  ]),
  PlotTemplate('Love letter', 'Letters', [
    TBox(20, 30, 7, 'script', 'My dearest,'),
    TBox(20, 50, 6, 'hand', '\n\n\n\n\nForever yours,'),
  ]),
  PlotTemplate('Letter to future me', 'Letters', [
    TBox(20, 25, 9, 'script', 'Dear Future Me,'),
    TBox(20, 50, 6, 'hand', 'Today is\nRight now I am\n\nI hope that you\n\n\nLove, me'),
  ]),
  PlotTemplate('Pen pal letter', 'Letters', [
    TBox(
      20,
      25,
      6,
      'hand',
      'Hi !\n\nMy name is      and I live in\nI like\n\nWhat do you like doing?\n\nWrite back soon,',
    ),
  ]),
  PlotTemplate('Reminder note', 'Letters', [
    TBox(20, 30, 10, 'bold', 'Reminder'),
    TBox(20, 55, 7, 'hand', 'Don\'t forget to'),
  ]),
  PlotTemplate('Sorry note', 'Letters', [TBox(20, 30, 7, 'hand', 'I\'m sorry.\n\n\n\nCan we talk?')]),
  // Practice.
  PlotTemplate('Pangram practice', 'Practice', [
    TBox(
      20,
      20,
      7,
      'hand',
      'The quick brown fox jumps over the lazy dog.\n\nPack my box with five dozen liquor jugs.\n\nHow vexingly quick daft zebras jump!\n\nSphinx of black quartz, judge my vow.',
    ),
  ]),
  PlotTemplate('Alphabet sampler (all styles)', 'Practice', [
    TBox(15, 20, 6, 'hand', 'Aa Bb Cc Dd Ee Ff Gg Hh Ii Jj Kk Ll Mm'),
    TBox(15, 40, 6, 'neat', 'Aa Bb Cc Dd Ee Ff Gg Hh Ii Jj Kk Ll Mm'),
    TBox(15, 60, 6, 'bold', 'Aa Bb Cc Dd Ee Ff Gg Hh Ii Jj Kk Ll Mm'),
    TBox(15, 80, 6, 'cursive', 'Aa Bb Cc Dd Ee Ff Gg Hh Ii Jj Kk Ll Mm'),
    TBox(15, 100, 6, 'script', 'Aa Bb Cc Dd Ee Ff Gg Hh Ii Jj Kk Ll Mm'),
    TBox(15, 120, 6, 'serif', 'Aa Bb Cc Dd Ee Ff Gg Hh Ii Jj Kk Ll Mm'),
    TBox(15, 140, 6, 'gothic', 'Aa Bb Cc Dd Ee Ff Gg Hh Ii Jj Kk Ll Mm'),
  ]),
  PlotTemplate('Font size ladder', 'Practice', [
    TBox(15, 15, 3, 'neat', 'Size 3 mm'),
    TBox(15, 25, 5, 'neat', 'Size 5 mm'),
    TBox(15, 40, 7, 'neat', 'Size 7 mm'),
    TBox(15, 60, 10, 'neat', 'Size 10 mm'),
    TBox(15, 85, 14, 'neat', 'Size 14 mm'),
    TBox(15, 120, 20, 'neat', 'Size 20'),
  ]),
  PlotTemplate('Signature practice', 'Practice', [
    TBox(20, 30, 9, 'script', 'Signature\n\nSignature\n\nSignature\n\nSignature'),
  ]),
  PlotTemplate('Pen test strip', 'Practice', [TBox(15, 20, 5, 'neat', 'Pen test: 0123456789 ABC abc !?.,;:')]),
  PlotTemplate('Lorem ipsum page', 'Practice', [
    TBox(
      20,
      20,
      6,
      'hand',
      'Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat.',
    ),
  ]),
  // Events.
  PlotTemplate('Party invitation', 'Events', [
    TBox(30, 40, 12, 'script', 'You\'re Invited!'),
    TBox(30, 75, 7, 'neat', 'What:\nWhen:\nWhere:\nRSVP:'),
  ]),
  PlotTemplate('Wedding invitation', 'Events', [
    TBox(30, 50, 10, 'script', 'Together with their families'),
    TBox(30, 80, 12, 'script', 'Name & Name'),
    TBox(
      30,
      110,
      6,
      'serif',
      'request the pleasure of your company\nat the celebration of their marriage\n\nDate\nTime\nPlace',
    ),
  ]),
  PlotTemplate('Save the date', 'Events', [
    TBox(30, 60, 14, 'script', 'Save the Date'),
    TBox(30, 100, 8, 'serif', 'Name & Name\nDate\nPlace'),
  ]),
  PlotTemplate('Menu card', 'Events', [
    TBox(70, 20, 12, 'script', 'Menu'),
    TBox(30, 50, 7, 'serif', 'Starter\n\n\nMain\n\n\nDessert'),
  ]),
  PlotTemplate('Certificate', 'Events', [
    TBox(30, 40, 14, 'gothic', 'Certificate'),
    TBox(30, 75, 7, 'serif', 'This is to certify that'),
    TBox(30, 100, 12, 'script', 'Name'),
    TBox(30, 130, 7, 'serif', 'has successfully completed'),
    TBox(30, 220, 6, 'neat', 'Signed:                         Date:'),
  ]),
  PlotTemplate('Award certificate', 'Events', [
    TBox(40, 40, 14, 'script', 'Well Done!'),
    TBox(30, 80, 7, 'serif', 'Awarded to'),
    TBox(30, 100, 12, 'script', 'Name'),
    TBox(30, 130, 7, 'serif', 'for'),
  ]),
  PlotTemplate('Raffle tickets', 'Events', [
    TBox(15, 20, 6, 'neat', 'No. 1'),
    TBox(70, 20, 6, 'neat', 'No. 2'),
    TBox(125, 20, 6, 'neat', 'No. 3'),
    TBox(15, 50, 6, 'neat', 'No. 4'),
    TBox(70, 50, 6, 'neat', 'No. 5'),
    TBox(125, 50, 6, 'neat', 'No. 6'),
  ]),
  PlotTemplate('Guest book page', 'Events', [
    TBox(30, 20, 12, 'script', 'Guest Book'),
    TBox(20, 50, 6, 'neat', 'Name                         Message'),
  ]),
  PlotTemplate('Coupon', 'Events', [
    TBox(20, 30, 12, 'bold', 'COUPON'),
    TBox(20, 55, 7, 'hand', 'This entitles the holder to\n\nValid until:'),
  ]),
];

// --- Generated templates: one per table, letter, digit, month and word list.

const kTimesMax = 12;

List<PlotTemplate> _generated() {
  final out = <PlotTemplate>[];
  for (var n = 1; n <= kTimesMax; n++) {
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
    out.add(
      PlotTemplate('Adding $n', 'Maths', [
        TBox(20, 15, 9, 'bold', 'Adding $n'),
        TBox(20, 35, 7, 'neat', [for (var i = 0; i <= 12; i++) '$i + $n ='].join('\n')),
      ]),
    );
    out.add(
      PlotTemplate('Taking away $n', 'Maths', [
        TBox(20, 15, 9, 'bold', 'Taking Away $n'),
        TBox(20, 35, 7, 'neat', [for (var i = n; i <= n + 12; i++) '$i - $n ='].join('\n')),
      ]),
    );
    out.add(
      PlotTemplate('Dividing by $n', 'Maths', [
        TBox(20, 15, 9, 'bold', 'Dividing by $n'),
        TBox(20, 35, 7, 'neat', [for (var i = 1; i <= 12; i++) '${i * n} / $n ='].join('\n')),
      ]),
    );
  }
  for (var c = 65; c <= 90; c++) {
    final u = String.fromCharCode(c), l = String.fromCharCode(c + 32);
    out.add(
      PlotTemplate('Letter practice: $u$l', 'Handwriting', [
        TBox(20, 15, 9, 'bold', 'Practise $u and $l'),
        for (var r = 0; r < 6; r++)
          TBox(20, 40.0 + r * 30, 12, r.isEven ? 'neat' : 'cursive', '$u $l $u $l $u $l $u $l'),
      ]),
    );
  }
  for (var d = 0; d <= 9; d++) {
    out.add(
      PlotTemplate('Number practice: $d', 'Handwriting', [
        TBox(20, 15, 9, 'bold', 'Practise $d'),
        for (var r = 0; r < 6; r++) TBox(20, 40.0 + r * 30, 12, 'neat', List.filled(10, '$d').join(' ')),
      ]),
    );
  }
  for (final (i, m) in kMonths.indexed) {
    out.add(
      PlotTemplate('$m calendar page', 'Calendar', [
        TBox(20, 15, 12, 'script', m),
        TBox(20, 40, 6, 'neat', 'Mon    Tue    Wed    Thu    Fri    Sat    Sun'),
        TBox(20, 250, 5, 'neat', 'Notes for ${kMonths[(i + 1) % 12]}:'),
      ]),
    );
  }
  for (final d in kWeekdays) {
    out.add(
      PlotTemplate('$d plan', 'Calendar', [
        TBox(20, 15, 12, 'script', d),
        TBox(20, 40, 6, 'neat', 'Morning:\n\n\nAfternoon:\n\n\nEvening:\n\n\nTo do:\n[ ]\n[ ]\n[ ]'),
      ]),
    );
  }
  for (final w in kWordLists.entries) {
    out.add(
      PlotTemplate('Words: ${w.key}', 'Vocabulary', [
        TBox(20, 15, 9, 'bold', w.key),
        TBox(20, 35, 7, 'neat', w.value.join('\n')),
      ]),
    );
    out.add(
      PlotTemplate('Copy the words: ${w.key}', 'Vocabulary', [
        TBox(20, 15, 9, 'bold', 'Copy: ${w.key}'),
        TBox(20, 35, 7, 'neat', w.value.map((e) => '$e   ______________').join('\n')),
      ]),
    );
  }
  return out;
}

const kMonths = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
const kWeekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

const kWordLists = <String, List<String>>{
  'Days of the week': kWeekdays,
  'Months': kMonths,
  'Colours': ['red', 'orange', 'yellow', 'green', 'blue', 'purple', 'pink', 'brown', 'black', 'white', 'grey'],
  'Numbers in words': [
    'one',
    'two',
    'three',
    'four',
    'five',
    'six',
    'seven',
    'eight',
    'nine',
    'ten',
    'eleven',
    'twelve',
  ],
  'Planets': ['Mercury', 'Venus', 'Earth', 'Mars', 'Jupiter', 'Saturn', 'Uranus', 'Neptune'],
  'Continents': ['Africa', 'Antarctica', 'Asia', 'Australia', 'Europe', 'North America', 'South America'],
  'Oceans': ['Pacific', 'Atlantic', 'Indian', 'Southern', 'Arctic'],
  'Shapes': ['circle', 'square', 'triangle', 'rectangle', 'oval', 'pentagon', 'hexagon', 'octagon', 'star', 'heart'],
  'Farm animals': ['cow', 'pig', 'sheep', 'goat', 'horse', 'chicken', 'duck', 'donkey'],
  'Wild animals': ['lion', 'tiger', 'elephant', 'giraffe', 'zebra', 'monkey', 'bear', 'wolf', 'fox'],
  'Fruit': ['apple', 'banana', 'orange', 'grape', 'pear', 'mango', 'lemon', 'cherry', 'peach', 'plum'],
  'Vegetables': ['carrot', 'potato', 'onion', 'pepper', 'tomato', 'cucumber', 'pea', 'bean', 'lettuce'],
  'Weather': ['sunny', 'rainy', 'cloudy', 'windy', 'snowy', 'stormy', 'foggy', 'hot', 'cold'],
  'Seasons': ['spring', 'summer', 'autumn', 'winter'],
  'Body parts': ['head', 'shoulders', 'knees', 'toes', 'eyes', 'ears', 'mouth', 'nose', 'hands', 'feet'],
  'Family': ['mother', 'father', 'sister', 'brother', 'grandmother', 'grandfather', 'aunt', 'uncle', 'cousin'],
  'Feelings': ['happy', 'sad', 'angry', 'scared', 'excited', 'tired', 'calm', 'proud', 'worried'],
  'Opposites': ['big - small', 'hot - cold', 'fast - slow', 'up - down', 'open - closed', 'old - new', 'day - night'],
  'Question words': ['who', 'what', 'where', 'when', 'why', 'how', 'which', 'whose'],
  'Tricky words': ['the', 'said', 'have', 'like', 'some', 'come', 'were', 'there', 'little', 'one', 'do', 'when'],
  'Science words': [
    'energy',
    'force',
    'gravity',
    'magnet',
    'circuit',
    'atom',
    'cell',
    'habitat',
    'liquid',
    'solid',
    'gas',
  ],
  'Maths words': [
    'add',
    'subtract',
    'multiply',
    'divide',
    'equals',
    'fraction',
    'total',
    'difference',
    'product',
    'remainder',
  ],
  'Musical instruments': ['piano', 'guitar', 'violin', 'drum', 'flute', 'trumpet', 'cello', 'harp', 'oud'],
  'Jobs': ['teacher', 'doctor', 'nurse', 'farmer', 'pilot', 'chef', 'engineer', 'artist', 'builder', 'scientist'],
  'Transport': ['car', 'bus', 'train', 'plane', 'boat', 'bicycle', 'tram', 'lorry', 'helicopter'],
  'School things': ['pencil', 'ruler', 'rubber', 'book', 'bag', 'desk', 'chair', 'board', 'scissors', 'glue'],
};

final List<PlotTemplate> kTemplates = [
  ..._handTemplates,
  ..._generated(),
  ..._handTemplates2,
  ..._generated2(),
  ..._handTemplates3,
  ..._generated3(),
];

/// Text to drop into a text box at the cursor. {name} etc. work with mail merge.
class Snippet {
  final String group, text;
  const Snippet(this.group, this.text);
}

const _phrases = <String, List<String>>{
  'Greetings': [
    'Dear {name},',
    'Hi {name},',
    'Hello {name}!',
    'Dear Sir or Madam,',
    'To whom it may concern,',
    'Dear friend,',
    'Dear Mum,',
    'Dear Dad,',
    'Dear Grandma,',
    'Dear Grandpa,',
    'Dear Teacher,',
    'Hey there!',
    'Good morning!',
    'Good afternoon,',
    'Good evening,',
    'Dear all,',
    'Hello everyone,',
    'Dear team,',
    'Dear neighbour,',
    'My dear {name},',
    'Dearest {name},',
    'Hiya!',
    'Greetings!',
    'Assalamu alaikum,',
    'Hello again!',
  ],
  'Closings': [
    'With love,',
    'Love,',
    'Lots of love,',
    'Best wishes,',
    'Kind regards,',
    'Best regards,',
    'Yours sincerely,',
    'Yours faithfully,',
    'Warm wishes,',
    'Many thanks,',
    'Thanks again,',
    'All the best,',
    'Cheers,',
    'See you soon,',
    'Take care,',
    'With gratitude,',
    'Fondly,',
    'Hugs,',
    'Your friend,',
    'Talk soon,',
    'With best wishes,',
    'Sincerely,',
    'Respectfully,',
    'Until next time,',
    'Ma\'a salama,',
  ],
  'Wishes': [
    'Happy Birthday!',
    'Many happy returns!',
    'Have a wonderful day!',
    'Wishing you all the best.',
    'Congratulations!',
    'Well done!',
    'So proud of you!',
    'Get well soon.',
    'Thinking of you.',
    'Thank you so much!',
    'Thank you for everything.',
    'You\'re the best!',
    'Good luck!',
    'Break a leg!',
    'Happy Anniversary!',
    'Happy New Year!',
    'Merry Christmas!',
    'Season\'s greetings!',
    'Eid Mubarak!',
    'Ramadan Kareem!',
    'Happy holidays!',
    'Happy Mother\'s Day!',
    'Happy Father\'s Day!',
    'Welcome home!',
    'Welcome to the world!',
    'Bon voyage!',
    'Enjoy your retirement!',
    'Happy graduation!',
    'Best of luck!',
    'Wishing you a speedy recovery.',
    'With deepest sympathy.',
    'Sending hugs.',
    'You did it!',
    'Have a great trip!',
    'Missing you.',
    'Can\'t wait to see you!',
    'Enjoy!',
    'Cheers to you!',
    'Here\'s to many more!',
    'Make a wish!',
  ],
  'Headings': [
    'Name:',
    'Date:',
    'Class:',
    'Teacher:',
    'Subject:',
    'Title:',
    'Notes',
    'Summary',
    'Questions',
    'Answers',
    'To do',
    'Done',
    'Ideas',
    'Important!',
    'Remember:',
    'Homework',
    'Due:',
    'Page:',
    'Score:',
    'Signed:',
    'Address:',
    'Phone:',
    'Email:',
    'From:',
    'To:',
    'Re:',
    'P.S.',
    'Total:',
    'Ingredients',
    'Method',
  ],
  'Labels': [
    'FRAGILE',
    'THIS WAY UP',
    'HANDLE WITH CARE',
    'KEEP DRY',
    'DO NOT OPEN UNTIL',
    'PRIVATE',
    'URGENT',
    'CONFIDENTIAL',
    'COPY',
    'DRAFT',
    'PAID',
    'RECEIVED',
    'APPROVED',
    'SAMPLE',
    'Best before:',
    'Use by:',
    'Made on:',
    'Contents:',
    'Belongs to:',
    'Please return to:',
  ],
  'Kitchen labels': [
    'Flour',
    'Plain flour',
    'Self-raising flour',
    'Sugar',
    'Brown sugar',
    'Icing sugar',
    'Salt',
    'Rice',
    'Basmati rice',
    'Pasta',
    'Spaghetti',
    'Oats',
    'Lentils',
    'Chickpeas',
    'Beans',
    'Coffee',
    'Tea',
    'Cocoa',
    'Honey',
    'Dates',
    'Nuts',
    'Almonds',
    'Raisins',
    'Cereal',
    'Breadcrumbs',
    'Baking powder',
    'Yeast',
    'Couscous',
    'Bulgur',
    'Popcorn',
  ],
  'Rooms': [
    'Kitchen',
    'Bedroom',
    'Bathroom',
    'Living room',
    'Dining room',
    'Office',
    'Garage',
    'Laundry',
    'Hallway',
    'Playroom',
  ],
  'School phrases': [
    'Show your working.',
    'Check your answers.',
    'Read the question carefully.',
    'Answer all questions.',
    'Use full sentences.',
    'Explain your reasoning.',
    'Label your diagram.',
    'Underline the title.',
    'Write the date.',
    'Leave a line between answers.',
    'Great work!',
    'Keep it up!',
    'Nearly there!',
    'Please see me.',
    'Excellent effort.',
    'Neat handwriting!',
    'Correct!',
    'Try again.',
    'Well explained.',
    'Remember capital letters and full stops.',
  ],
  'Hello in other languages': [
    'Hola',
    'Bonjour',
    'Hallo',
    'Ciao',
    'Ola',
    'Hej',
    'Salaam',
    'Marhaba',
    'Konnichiwa',
    'Ni hao',
    'Namaste',
    'Jambo',
    'Sawubona',
    'Merhaba',
    'Ahoj',
    'Czesc',
    'Szia',
    'Zdravo',
    'Privet',
    'Shalom',
    'Annyeong',
    'Xin chao',
    'Sawasdee',
    'Kamusta',
    'Selamat pagi',
    'Aloha',
    'Kia ora',
    'Hei',
    'Dia dhuit',
    'Saluton',
  ],
  'Copy practice': [
    'A journey of a thousand miles begins with a single step.',
    'Actions speak louder than words.',
    'All that glitters is not gold.',
    'Better late than never.',
    'Practice makes perfect.',
    'Every cloud has a silver lining.',
    'Look before you leap.',
    'Many hands make light work.',
    'Slow and steady wins the race.',
    'The early bird catches the worm.',
    'Where there is a will, there is a way.',
    'Knowledge is power.',
    'Honesty is the best policy.',
    'Two heads are better than one.',
    'Do not count your chickens before they hatch.',
    'Rome was not built in a day.',
    'When in Rome, do as the Romans do.',
    'An apple a day keeps the doctor away.',
    'Time flies.',
    'Laughter is the best medicine.',
    'Patience is a virtue.',
    'Fortune favours the bold.',
    'The pen is mightier than the sword.',
    'A friend in need is a friend indeed.',
    'Birds of a feather flock together.',
    'Curiosity killed the cat.',
    'Easy come, easy go.',
    'Great minds think alike.',
    'Haste makes waste.',
    'If at first you do not succeed, try, try again.',
    'It is never too late to learn.',
    'Less is more.',
    'No pain, no gain.',
    'Out of sight, out of mind.',
    'Still waters run deep.',
    'The best things in life are free.',
    'There is no place like home.',
    'Variety is the spice of life.',
    'You reap what you sow.',
    'A picture is worth a thousand words.',
    'Beauty is in the eye of the beholder.',
    'Better safe than sorry.',
    'Do unto others as you would have them do unto you.',
    'Every dog has its day.',
    'Hope for the best, prepare for the worst.',
    'Kill two birds with one stone.',
    'Learn from your mistakes.',
    'Make hay while the sun shines.',
    'Necessity is the mother of invention.',
    'One step at a time.',
    'Seeing is believing.',
    'Strike while the iron is hot.',
    'The grass is always greener on the other side.',
    'Things take time.',
    'Well begun is half done.',
    'What goes around comes around.',
    'You cannot judge a book by its cover.',
    'A little goes a long way.',
    'All good things come to those who wait.',
    'Absence makes the heart grow fonder.',
    'Every little helps.',
    'First things first.',
    'Good things come in small packages.',
    'Home is where the heart is.',
    'It takes two to tango.',
    'Keep calm and carry on.',
    'Little by little, a little becomes a lot.',
    'Measure twice, cut once.',
    'Never say never.',
    'Old habits die hard.',
    'Practice what you preach.',
    'Read between the lines.',
    'Silence is golden.',
    'The more, the merrier.',
    'Tomorrow is another day.',
    'Waste not, want not.',
    'Where there is smoke, there is fire.',
    'You learn something new every day.',
    'Small steps every day.',
    'Dream big, work hard.',
  ],
};

/// Every phrase snippet, by group.
final List<Snippet> kSnippets = [
  for (final e in [..._phrases.entries, ..._phrases2.entries, ..._phrases3.entries])
    for (final t in e.value) Snippet(e.key, t),
];

/// Date and time formats for "Insert date" (each a real insert).
const kDateFormats = <String>[
  'd MMMM yyyy',
  'MMMM d, yyyy',
  'dd/MM/yyyy',
  'MM/dd/yyyy',
  'yyyy-MM-dd',
  'd.M.yyyy',
  'EEEE',
  'EEEE d MMMM',
  'EEEE, MMMM d',
  'EEEE d MMMM yyyy',
  'd MMM yyyy',
  'MMM d',
  'MMMM yyyy',
  'yyyy',
  'MMMM',
  'HH:mm',
  'h:mm a',
  'EEEE HH:mm',
  'dd/MM/yyyy HH:mm',
  'Week w',
  ..._dateFormats2,
  ..._dateFormats3,
];

/// Formats [t] with a small subset of the usual date pattern letters
/// (d dd M MM MMM MMMM yy yyyy EEEE H HH h mm a w).
String formatDate(DateTime t, String pattern) {
  String two(int n) => n.toString().padLeft(2, '0');
  final jan1 = DateTime(t.year, 1, 1);
  final week = ((t.difference(jan1).inDays + jan1.weekday - 1) ~/ 7) + 1;
  final tokens = <String, String>{
    'EEEE': kWeekdays[t.weekday - 1],
    'MMMM': kMonths[t.month - 1],
    'MMM': kMonths[t.month - 1].substring(0, 3),
    'yyyy': '${t.year}',
    'MM': two(t.month),
    'dd': two(t.day),
    'HH': two(t.hour),
    'mm': two(t.minute),
    'yy': two(t.year % 100),
    'M': '${t.month}',
    'd': '${t.day}',
    'H': '${t.hour}',
    'h': '${t.hour % 12 == 0 ? 12 : t.hour % 12}',
    'a': t.hour < 12 ? 'am' : 'pm',
    'w': '$week',
  };
  // Longest first, and whole words only, so "Week" stays a word.
  final re = RegExp('\\b(?:${tokens.keys.join('|')})\\b');
  return pattern.splitMapJoin(re, onMatch: (m) => tokens[m[0]]!, onNonMatch: (s) => s);
}

/// On-screen guide lines (never plotted).
class Guide {
  final String name, kind;
  final double a, b; // spacing / size parameters, mm
  const Guide(this.name, this.kind, [this.a = 0, this.b = 0]);
}

const kGuides = <Guide>[
  Guide('Ruled, narrow (6 mm)', 'ruled', 6),
  Guide('Ruled, college (7.1 mm)', 'ruled', 7.1),
  Guide('Ruled, 8 mm', 'ruled', 8),
  Guide('Ruled, wide (8.7 mm)', 'ruled', 8.7),
  Guide('Ruled, 10 mm', 'ruled', 10),
  Guide('Ruled, 12 mm (early years)', 'ruled', 12),
  Guide('Ruled with margin', 'ruled', 8, 30),
  Guide('Graph, 5 mm', 'grid', 5),
  Guide('Graph, 10 mm', 'grid', 10),
  Guide('Graph, 1/4 in', 'grid', 6.35),
  Guide('Dot grid, 5 mm', 'dots', 5),
  Guide('Dot grid, 10 mm', 'dots', 10),
  Guide('Isometric, 10 mm', 'iso', 10),
  Guide('Music staves', 'staff', 2, 20),
  Guide('Handwriting, 3 mm x-height', 'calli', 3),
  Guide('Handwriting, 4 mm x-height', 'calli', 4),
  Guide('Handwriting, 5 mm x-height', 'calli', 5),
  Guide('Handwriting, 7 mm x-height', 'calli', 7),
  Guide('Two columns', 'cols', 2),
  Guide('Three columns', 'cols', 3),
  Guide('Cornell notes', 'cornell'),
  Guide('Rule of thirds', 'thirds'),
  Guide('Centre cross', 'cross'),
  Guide('Golden ratio', 'golden'),
  Guide('Card fold (A5 halves)', 'fold', 148.5),
  Guide('Quarter fold', 'quarter'),
  Guide('Envelope address zone', 'envelope'),
  Guide('Label sheet 2 x 7', 'labels', 2, 7),
  Guide('Label sheet 3 x 8', 'labels', 3, 8),
  Guide('Business cards 2 x 5', 'labels', 2, 5),
  Guide('Ruled, 5 mm', 'ruled', 5),
  Guide('Ruled, 14 mm (first writing)', 'ruled', 14),
  Guide('Graph, 2 mm', 'grid', 2),
  Guide('Graph, 1 in', 'grid', 25.4),
  Guide('Dot grid, 2.5 mm', 'dots', 2.5),
  Guide('Isometric, 5 mm', 'iso', 5),
  Guide('Label sheet 2 x 8', 'labels', 2, 8),
  Guide('Label sheet 3 x 7', 'labels', 3, 7),
  Guide('Label sheet 4 x 10', 'labels', 4, 10),
  Guide('A6 quarters', 'labels', 2, 2),
  ..._guides2,
  ..._guides3,
];
