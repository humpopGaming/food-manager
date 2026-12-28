/// The fixed, name-free keys Categories are reported under (spec 033 FR-005). Derived from the
/// Category's identity, never its current name, so a renamed default keeps its key and nothing the
/// user typed leaves the device.
const Map<String, String> _defaultKeys = <String, String>{
  '00000000-0000-0000-0000-000000000000': 'produce',
  '00000000-0001-0001-0001-000000000000': 'dairy',
  '00000000-0002-0002-0002-000000000000': 'bakery',
  '00000000-0003-0003-0003-000000000000': 'meat_and_fish',
  '00000000-0004-0004-0004-000000000000': 'tinned_and_jarred',
  '00000000-0005-0005-0005-000000000000': 'frozen',
  '00000000-0006-0006-0006-000000000000': 'drinks',
  '00000000-0007-0007-0007-000000000000': 'snacks',
  '00000000-0008-0008-0008-000000000000': 'household',
  '00000000-0009-0009-0009-000000000000': 'uncategorised',
};

String categoryKeyFor(String categoryId) => _defaultKeys[categoryId] ?? 'custom';

/// How many Categories the user has (FR-006).
String categoriesBucket(int count) {
  if (count <= 5) return '1-5';
  if (count <= 10) return '6-10';
  if (count <= 20) return '11-20';
  return '21+';
}

/// How many corrections are stored (FR-006).
String correctionsBucket(int count) {
  if (count <= 0) return '0';
  if (count <= 10) return '1-10';
  if (count <= 50) return '11-50';
  if (count <= 200) return '51-200';
  return '201+';
}
