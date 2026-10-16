# Not driven by the automated device suite (spec 030)

One line each: the scenario and why a UI test cannot drive it. They are the manual items M1-M5 in
`quickstart.md` and `RELEASE-CHECKLIST.md` section 2c.

- Sign in with a real Amazon, Google or Microsoft account (M1): needs a real provider login page and credentials; the suite covers the app side with fakes and the server side with provider stubs.
- Cancelling at the real provider's login page and returning through the Android browser tab (M1): needs the real Custom Tab and the `com.humpopgaming.foodmanager.auth` callback activity on a physical phone.
- Linking Alexa from the real Alexa app's in-app browser, then Check connection (M2): needs the real Alexa app and a linked Amazon account; the suite plays Amazon's part over HTTP (`/oauth/authorize` to `/oauth/token`).
- Whether Login with Amazon returns the same `user_id` in the Alexa app browser and a phone browser (M2, spike T001): needs a real Amazon login in both contexts; the design does not depend on the answer (merge covers it).
- An existing Google-linked install updating to this build keeps its session and Alexa link (M3): needs an install made from the previous build with real Google and Alexa state.
- The email code arriving in a real inbox through SES, and the resend cooldown against it (M4): needs a verified SES sender and a real mailbox; the suite reads the code from the Development-only code sink.
- Slow-network behaviour (M5): needs an emulator or phone network profile such as EDGE; the suite covers the no-connection path with a refused connection.
