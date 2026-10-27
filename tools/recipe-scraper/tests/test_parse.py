import json
import os
import unittest

from recipe_scraper.parse import (
    find_recipe_nodes, normalise, parse_duration_minutes, parse_page, parse_servings, read_page, recipe_id,
)

FIXTURES = os.path.join(os.path.dirname(__file__), "fixtures")


def page(name):
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as f:
        return f.read()


class ParsePageTests(unittest.TestCase):
    def test_a_plain_recipe_page_gives_the_facts_and_a_link(self):
        records, skipped = parse_page(page("recipe_basic.html"), "https://madeup.example.com/lemon-chicken?x=1#top")

        self.assertEqual(skipped, [])
        r = records[0]
        self.assertEqual(r["title"], "Lemon & herb chicken traybake")
        self.assertEqual(r["servings"], 4)
        self.assertEqual(r["prepMinutes"], 15)
        self.assertEqual(r["cookMinutes"], 65)
        self.assertEqual(r["sourceUrl"], "https://madeup.example.com/lemon-chicken?x=1")  # fragment dropped
        self.assertEqual(r["sourceName"], "Made Up Publisher")
        self.assertEqual(r["imageUrl"], "https://madeup.example.com/img/lemon-chicken.jpg")
        self.assertEqual(r["id"], recipe_id("https://madeup.example.com/lemon-chicken?x=1"))
        self.assertEqual(r["ingredients"][0], {"quantity": 800.0, "unit": "g", "name": "chicken thighs"})
        self.assertEqual(r["ingredients"][2], {"quantity": 1.5, "unit": "cups", "name": "baby potatoes"})
        self.assertEqual(r["ingredients"][3], {"quantity": 1.5, "unit": "tbsp", "name": "olive oil"})
        self.assertEqual(r["ingredients"][4], {"name": "salt and pepper"})

    def test_the_method_and_description_are_never_kept(self):
        records, _ = parse_page(page("recipe_basic.html"), "https://madeup.example.com/lemon-chicken")

        dumped = json.dumps(records)
        self.assertNotIn("ZZ-METHOD-MARKER", dumped)
        self.assertNotIn("roast everything", dumped)
        self.assertNotIn("made-up description", dumped)
        for banned in ("method", "recipeInstructions", "description", "notes"):
            self.assertNotIn(banned, records[0])

    def test_tags_come_from_what_the_page_declares_plus_main_ingredients(self):
        records, _ = parse_page(page("recipe_basic.html"), "https://madeup.example.com/lemon-chicken")

        tags = set(records[0]["tags"])
        self.assertTrue({"gluten-free", "dairy-free", "dinner", "easy", "chicken"} <= tags, tags)
        self.assertNotIn("vegan", tags)
        self.assertNotIn("vegetarian", tags)

    def test_a_graph_with_list_types_and_yields_reads_and_uses_total_time(self):
        records, skipped = parse_page(page("recipe_graph.html"), "https://graph.example.com/stew")

        self.assertEqual(skipped, [])
        r = records[0]
        self.assertEqual(r["servings"], 6)
        self.assertEqual(r["cookMinutes"], 45)
        self.assertNotIn("prepMinutes", r)
        self.assertEqual(r["imageUrl"], "https://img.example.com/a.jpg")
        self.assertEqual(r["sourceName"], "graph.example.com")
        self.assertEqual(r["ingredients"][2], {"quantity": 2.0, "unit": "cloves", "name": "garlic"})
        self.assertIn("beans", r["tags"])

    def test_a_page_with_no_recipe_data_is_reported_not_crashed_on(self):
        self.assertEqual(parse_page(page("no_recipe.html"), "https://x.example.com/a"), ([], ["no recipe data"]))
        self.assertEqual(parse_page("", "https://x.example.com/a"), ([], ["no recipe data"]))
        self.assertEqual(parse_page("<html><<<>>> not really html", "https://x.example.com/a")[0], [])

    def test_a_malformed_script_is_skipped_and_the_rest_of_the_page_still_counts(self):
        records, skipped = parse_page(page("malformed.html"), "https://x.example.com/a")

        self.assertEqual([r["title"] for r in records], ["Survivor"])
        self.assertEqual(skipped, [])

    def test_diets_are_never_guessed(self):
        scripts, _ = read_page(page("diets.html"))
        results = [normalise(n, "https://x.example.com/a") for n in find_recipe_nodes(scripts)]

        records = {r["title"]: r for r, _ in results if r}
        self.assertEqual(set(records["Declared vegan"]["tags"]), {"vegan", "vegetarian", "dairy-free", "pasta"})
        # All-plant ingredients, but the page did not say so: no diet tag at all.
        self.assertEqual(records["Looks vegetarian but declares nothing"]["tags"], [])
        self.assertEqual(sorted(reason for r, reason in results if not r), ["no ingredients", "no servings"])

    def test_one_page_gives_one_recipe(self):
        records, skipped = parse_page(page("diets.html"), "https://x.example.com/a")

        self.assertEqual([r["title"] for r in records], ["Declared vegan"])
        self.assertIn("more than one recipe on the page (kept the first)", skipped)


class FieldTests(unittest.TestCase):
    def test_durations(self):
        self.assertEqual(parse_duration_minutes("PT1H30M"), 90)
        self.assertEqual(parse_duration_minutes("P0DT45M"), 45)
        self.assertEqual(parse_duration_minutes("PT90S"), 2)
        self.assertEqual(parse_duration_minutes("P1D"), 1440)
        for odd in (None, "", "PT0M", "45 minutes", 45, "P30D", "PT"):
            self.assertIsNone(parse_duration_minutes(odd), odd)

    def test_servings(self):
        self.assertEqual(parse_servings("4"), 4)
        self.assertEqual(parse_servings(4), 4)
        self.assertEqual(parse_servings("Serves 6-8"), 6)
        self.assertEqual(parse_servings(["", "12 portions"]), 12)
        for odd in (None, "", "a few", 0, "0", "5000", True, {}):
            self.assertIsNone(parse_servings(odd), odd)

    def test_the_id_is_stable_and_differs_by_address(self):
        self.assertEqual(recipe_id("https://a.example.com/x"), recipe_id("https://a.example.com/x"))
        self.assertNotEqual(recipe_id("https://a.example.com/x"), recipe_id("https://a.example.com/y"))
        self.assertRegex(recipe_id("https://a.example.com/x"), r"^ix-[0-9a-f]{16}$")


if __name__ == "__main__":
    unittest.main()
