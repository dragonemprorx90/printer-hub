"""Quick checks of the settings allow-list, no OrcaSlicer needed:
python3 slicer/test_overrides.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import server  # noqa: E402


class Overrides(unittest.TestCase):
    def test_process_and_filament(self):
        o = server.overrides('{"process": {"travel_speed": "300", "xy_hole_compensation": "-0.1",'
                             ' "infill_wall_overlap": "20%"}, "filaments": [{"slow_down_layer_time": "8"}, null]}')
        self.assertEqual(o['process'], {'travel_speed': '300', 'xy_hole_compensation': '-0.1',
                                        'infill_wall_overlap': '20%'})
        self.assertEqual(o['filaments'], [{'slow_down_layer_time': ['8']}, {}])

    def test_shorthands_and_bools(self):
        o = server.overrides('{"process": {"spiral_mode": true}, "filaments": [{"nozzle_temperature": 215}]}')
        self.assertEqual(o['process'], {'spiral_mode': '1'})
        self.assertEqual(o['filaments'][0]['nozzle_temperature_initial_layer'], ['215'])

    def test_refuses_unknown_and_bad_values(self):
        for raw in ('{"process": {"machine_start_gcode": "G28"}}',
                    '{"process": {"travel_speed": "300; M104 S300"}}',
                    '{"filaments": {"a": 1}}', '[1]', 'not json'):
            with self.assertRaises(ValueError, msg=raw):
                server.overrides(raw)

    def test_old_app_still_works(self):
        self.assertEqual(server.overrides(''), {'process': {}, 'filaments': []})


if __name__ == '__main__':
    unittest.main()
