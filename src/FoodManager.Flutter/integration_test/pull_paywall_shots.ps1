# Copies the paywall screenshots the capture test left on the emulator into assets/paywall/.
# See "Paywall screenshots" in integration_test/README.md. Run from src/FoodManager.Flutter.
$package = 'com.humpopgaming.foodmanager'
$names = 'recipes_1', 'recipes_2', 'meal_planner_1', 'meal_planner_2', 'list_prediction_1', 'more_icons_1', 'more_icons_2', 'ad_free_1'
New-Item -ItemType Directory -Force assets/paywall | Out-Null
foreach ($n in $names) {
  # cmd handles the binary redirect; PowerShell 5.1's own `>` would corrupt the PNG.
  cmd /c "adb exec-out run-as $package cat cache/paywall_shots/$n.png > assets\paywall\$n.png"
}
Get-ChildItem assets/paywall | Select-Object Name, Length
