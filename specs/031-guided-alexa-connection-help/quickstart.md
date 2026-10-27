# Quickstart: verifying Guided Alexa Connection Help

## Automated
```powershell
cd src/FoodManager.Flutter
flutter test test/services/alexa_diagnosis_test.dart test/services/link_recheck_session_test.dart test/services/alexa_connection_service_test.dart test/pages/alexa_troubleshooting_page_test.dart
flutter analyze
./deploy/test-all.ps1        # full run before PR
```

## Emulator (device suite, required: connect flow touched)
`./deploy/run.ps1` starts the dev app against the local API. Then run `flutter test --flavor dev integration_test/multi_provider_sign_in_and_identity_test.dart` (scenario 5) against the branch API run locally in Development.

## By hand on the Pixel 8 Pro (wording + auto-detect), per docs/ALEXA-TROUBLESHOOTING.md §2
1. Disconnect Alexa in the app. Connect to Alexa > Check connection: expect the "still thinks it's connected" card.
2. Follow its steps literally in the Alexa app (check each label exists). Return to the app: expect Connected within ~10 s, no tap.
3. Airplane mode on the help page: expect the "No connection" card, no dialog; turn it off: card recovers, checking resumes.
4. Expand "Still stuck?", Copy code, paste somewhere: `FM-…`, no personal data.
5. Run the spike protocol in research.md §6 and record the result there.
