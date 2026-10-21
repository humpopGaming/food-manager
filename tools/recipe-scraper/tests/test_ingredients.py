import unittest

from recipe_scraper.ingredients import parse_ingredient_line as p


class IngredientTests(unittest.TestCase):
    def test_amount_unit_and_name(self):
        self.assertEqual(p("500 g chicken thighs"), {"quantity": 500.0, "unit": "g", "name": "chicken thighs"})
        self.assertEqual(p("2 tbsp of olive oil"), {"quantity": 2.0, "unit": "tbsp", "name": "olive oil"})

    def test_fractions_in_all_their_forms(self):
        self.assertEqual(p("1/2 cup milk")["quantity"], 0.5)
        self.assertEqual(p("1 1/2 cups milk")["quantity"], 1.5)
        self.assertEqual(p("1½ cups milk")["quantity"], 1.5)
        self.assertEqual(p("½ tsp salt")["quantity"], 0.5)
        self.assertAlmostEqual(p("⅓ cup sugar")["quantity"], 0.3333, places=4)

    def test_a_range_keeps_the_first_number(self):
        self.assertEqual(p("2-3 cloves garlic"), {"quantity": 2.0, "unit": "cloves", "name": "garlic"})

    def test_no_amount_keeps_the_whole_line_as_the_name(self):
        self.assertEqual(p("salt and pepper"), {"quantity": None, "unit": None, "name": "salt and pepper"})
        self.assertEqual(p("3 cups"), {"quantity": None, "unit": None, "name": "3 cups"})

    def test_a_count_with_no_unit(self):
        self.assertEqual(p("2 lemons"), {"quantity": 2.0, "unit": None, "name": "lemons"})

    def test_bullets_entities_and_blank_lines(self):
        self.assertEqual(p("• 1 cup rice")["name"], "rice")
        self.assertEqual(p("1 cup mac &amp; cheese")["name"], "mac & cheese")
        self.assertIsNone(p(""))
        self.assertIsNone(p("   "))
        self.assertIsNone(p("-"))
        self.assertIsNone(p(None))

    def test_a_zero_denominator_does_not_crash(self):
        self.assertEqual(p("1/0 cup rice")["name"], "rice")


if __name__ == "__main__":
    unittest.main()
