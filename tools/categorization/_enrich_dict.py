import json, collections

path = 'tools/categorization/seed_grocery_items.json'
d = json.load(open(path))
items = d['items']
existing = {i['name'] for i in items}

new_items = [
    ("gouda", "dairy"), ("edam", "dairy"), ("babybel", "dairy"), ("quark", "dairy"),
    ("kefir", "dairy"), ("brie", "dairy"), ("camembert", "dairy"), ("ricotta", "dairy"),
    ("mascarpone", "dairy"), ("stilton", "dairy"), ("red leicester", "dairy"), ("clotted cream", "dairy"),

    ("asparagus", "fruit and vegetables"), ("shallots", "fruit and vegetables"),
    ("rhubarb", "fruit and vegetables"), ("jalapenos", "fruit and vegetables"),
    ("romaine lettuce", "fruit and vegetables"), ("mandarins", "fruit and vegetables"),
    ("chard", "fruit and vegetables"), ("okra", "fruit and vegetables"),
    ("fennel", "fruit and vegetables"), ("turnips", "fruit and vegetables"),

    ("ciabatta", "bakery"), ("focaccia", "bakery"), ("panettone", "bakery"),
    ("eclairs", "bakery"), ("pretzel", "bakery"), ("teacakes", "bakery"),
    ("danish pastry", "bakery"), ("cinnamon rolls", "bakery"), ("stollen", "bakery"),

    ("capers", "tinned and jarred food"), ("artichoke hearts", "tinned and jarred food"),
    ("marmite", "tinned and jarred food"), ("piccalilli", "tinned and jarred food"),
    ("branston pickle", "tinned and jarred food"), ("red pepper hummus jar", "tinned and jarred food"),
    ("mustard pickle", "tinned and jarred food"), ("tinned mandarins", "tinned and jarred food"),

    ("frozen onion rings", "frozen food"), ("frozen edamame", "frozen food"),
    ("frozen dumplings", "frozen food"), ("frozen fish pie", "frozen food"),
    ("frozen hash browns", "frozen food"), ("frozen falafel", "frozen food"),

    ("kombucha", "soft drinks and juice"), ("root beer", "soft drinks and juice"),
    ("elderflower cordial", "soft drinks and juice"), ("rooibos tea", "soft drinks and juice"),
    ("protein shake", "soft drinks and juice"), ("kefir drink", "soft drinks and juice"),
    ("green tea", "soft drinks and juice"), ("chai tea", "soft drinks and juice"),

    ("non alcoholic gin", "alcohol"), ("non alcoholic beer", "alcohol"), ("mulled wine", "alcohol"),

    ("pork scratchings", "snacks and sweets"), ("beef jerky", "snacks and sweets"),
    ("rice crackers", "snacks and sweets"), ("turkish delight", "snacks and sweets"),
    ("fudge", "snacks and sweets"), ("honeycomb", "snacks and sweets"),
    ("popping candy", "snacks and sweets"),

    ("kitchen towels", "household cleaning"), ("washing up gloves", "household cleaning"),
    ("fabric conditioner", "household cleaning"), ("multi surface spray", "household cleaning"),
    ("recycling bags", "household cleaning"), ("dishwasher salt", "household cleaning"),
    ("descaler", "household cleaning"), ("furniture polish", "household cleaning"),
]

added = 0
for name, label in new_items:
    if name in existing:
        continue
    items.append({"name": name, "label": label})
    existing.add(name)
    added += 1

print("added", added, "new total", len(items))

target = 500
excess = len(items) - target
if excess > 0:
    by_label = collections.OrderedDict()
    for it in items:
        by_label.setdefault(it['label'], []).append(it)
    candidates = sorted(
        [l for l in by_label if l not in {"dairy", "bakery"}],
        key=lambda l: -len(by_label[l])
    )
    i = 0
    while excess > 0:
        l = candidates[i % len(candidates)]
        if len(by_label[l]) > 12:
            by_label[l].pop()
            excess -= 1
        i += 1
    items = [it for l in by_label for it in by_label[l]]

print("final total", len(items))
d['items'] = items
json.dump(d, open(path, 'w'), indent=2)
