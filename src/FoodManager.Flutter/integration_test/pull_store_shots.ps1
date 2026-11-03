# Copies the store screenshots the capture test left on the emulator into
# android/fastlane/metadata/android/en-GB/images/phoneScreenshots/ and deploy/store-listing/.
# See "Store screenshots" in integration_test/README.md. Run from src/FoodManager.Flutter.
$package = 'com.humpopgaming.foodmanager'
$names = '1_lists', '2_list', '3_categories', '4_recipes', '5_meal_planner'
$dest = 'android/fastlane/metadata/android/en-GB/images/phoneScreenshots'
New-Item -ItemType Directory -Force $dest | Out-Null
foreach ($n in $names) {
  # cmd handles the binary redirect; PowerShell 5.1's own `>` would corrupt the PNG.
  cmd /c "adb exec-out run-as $package cat cache/store_shots/$n.png > $dest\$n.png"
}
Get-ChildItem $dest | Select-Object Name, Length
